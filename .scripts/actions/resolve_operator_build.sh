#!/usr/bin/env bash
# Writes to $OUTPUT which build of the operator image $OPERATOR:$OPERATOR_VERSION is, as JSON:
# the digest the tag points to now, and, from the keyless cosign signature, the commit and the
# build run it came from.
#
# A tag such as 0.0.0-pr42 is overwritten by every push, so only the digest and the signature say
# what was tested. The claims are read from the signing certificate, and trusted only when
# `cosign verify` accepts the signature for the operator repository's build workflow.
# $OUTPUT is written however the script ends: a field that cannot be determined is null, with a
# warning.

set -euo pipefail
[ -n "${RUNNER_DEBUG+set}" ] && set -x

REGISTRY=oci.stackable.tech
IMAGE_PATH="sdp/${OPERATOR}-operator"
SOURCE_REPOSITORY="stackabletech/${OPERATOR}-operator"
ARCH=$("$GITHUB_ACTION_PATH/../.scripts/actions/get_architecture.sh")
WORK=$(mktemp -d)

warn() {
  echo "::warning title=Operator build::$1"
}

IMAGE_DIGEST=""
PLATFORM_DIGEST=""
VERIFIED=false
SOURCE_SHA=""
SOURCE_REF=""
BUILD_RUN_URL=""
HEAD_SHA=""

write_output() {
  local status=$?
  if [ "$status" -ne 0 ]; then
    warn "resolving the build of ${IMAGE_PATH}:${OPERATOR_VERSION} failed, so run.json records only what was known by then"
  fi
  jq -n \
    --arg name "$OPERATOR" \
    --arg version "$OPERATOR_VERSION" \
    --arg image "${REGISTRY}/${IMAGE_PATH}:${OPERATOR_VERSION}" \
    --arg image_digest "$IMAGE_DIGEST" \
    --arg platform_digest "$PLATFORM_DIGEST" \
    --argjson signature_verified "$VERIFIED" \
    --arg source_repository "$SOURCE_REPOSITORY" \
    --arg source_ref "$SOURCE_REF" \
    --arg source_sha "$SOURCE_SHA" \
    --arg head_sha "$HEAD_SHA" \
    --arg build_run_url "$BUILD_RUN_URL" \
    'def opt: if . == "" then null else . end;
     {name: $name, version: $version, image: $image, image_digest: ($image_digest | opt),
      platform_digest: ($platform_digest | opt), signature_verified: $signature_verified,
      source_repository: $source_repository, source_ref: ($source_ref | opt),
      source_sha: ($source_sha | opt), head_sha: ($head_sha | opt),
      build_run_url: ($build_run_url | opt)}' > "$OUTPUT"
  cat "$OUTPUT"
  rm -rf "$WORK"
  echo "::endgroup::"
}
trap write_output EXIT

echo "::group::Resolve the build of ${IMAGE_PATH}:${OPERATOR_VERSION}"

# A registry that does not answer would otherwise hold the job until its timeout.
TOKEN=$(curl -fsS --max-time 60 "https://${REGISTRY}/service/token?service=harbor-registry&scope=repository:${IMAGE_PATH}:pull" | jq -r .token)
registry_get() {
  curl -fsSL --max-time 60 -H "Authorization: Bearer ${TOKEN}" -H "Accept: $1" "https://${REGISTRY}/v2/${IMAGE_PATH}/$2"
}

INDEX_ACCEPT='application/vnd.oci.image.index.v1+json,application/vnd.docker.distribution.manifest.list.v2+json'
registry_get "$INDEX_ACCEPT" "manifests/${OPERATOR_VERSION}" > "$WORK/index.json"
IMAGE_DIGEST="sha256:$(sha256sum < "$WORK/index.json" | cut -d ' ' -f 1)"
PLATFORM_DIGEST=$(jq -r --arg arch "$ARCH" '[.manifests[]? | select(.platform.os == "linux" and .platform.architecture == $arch) | .digest][0] // empty' "$WORK/index.json")
echo "${REGISTRY}/${IMAGE_PATH}:${OPERATOR_VERSION} is ${IMAGE_DIGEST} (linux/${ARCH}: ${PLATFORM_DIGEST:-none})"

if cosign verify \
  --certificate-identity-regexp "^https://github\.com/${SOURCE_REPOSITORY}/\.github/workflows/build\.yaml@" \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com \
  "${REGISTRY}/${IMAGE_PATH}@${IMAGE_DIGEST}" > /dev/null; then
  VERIFIED=true
else
  warn "${IMAGE_PATH}@${IMAGE_DIGEST} has no signature from ${SOURCE_REPOSITORY}'s build workflow, so run.json does not say which commit it was built from"
fi

if [ "$VERIFIED" == true ]; then
  # The index can have more than one signature. If their certificates name different commits,
  # none of them is recorded.
  registry_get 'application/vnd.oci.image.index.v1+json' "referrers/${IMAGE_DIGEST}" \
    | jq -r '.manifests[] | select(.artifactType == "application/vnd.dev.sigstore.bundle.v0.3+json") | .digest' > "$WORK/bundles"
  : > "$WORK/claims"
  while read -r bundle_manifest; do
    layer=$(registry_get 'application/vnd.oci.image.manifest.v1+json' "manifests/${bundle_manifest}" | jq -r '.layers[0].digest')
    registry_get '*/*' "blobs/${layer}" \
      | jq -r '.verificationMaterial.certificate.rawBytes // .verificationMaterial.x509CertificateChain.certificates[0].rawBytes' \
      | base64 -d > "$WORK/cert.der"
    openssl x509 -inform der -in "$WORK/cert.der" -noout -text > "$WORK/cert.txt"
    # Fulcio, Sigstore's certificate authority, writes the identity of the CI run that signed into
    # the certificate as X.509 extensions under Sigstore's OID 1.3.6.1.4.1.57264:
    # .1.13 is the commit the workflow ran on, .1.14 its ref and .1.21 the URL of the run.
    # https://github.com/sigstore/fulcio/blob/main/docs/oid-info.md lists them. Sigstore marks an
    # extension it replaces as deprecated rather than reusing its number, as it did with .1.3.
    sha=$(grep -A1 '1\.3\.6\.1\.4\.1\.57264\.1\.13:' "$WORK/cert.txt" | grep -oE '[0-9a-f]{40}' | head -1 || true)
    ref=$(grep -A1 '1\.3\.6\.1\.4\.1\.57264\.1\.14:' "$WORK/cert.txt" | grep -oE 'refs/[A-Za-z0-9._/-]+' | head -1 || true)
    run=$(grep -A1 '1\.3\.6\.1\.4\.1\.57264\.1\.21:' "$WORK/cert.txt" | grep -oE 'https://github\.com/[A-Za-z0-9._/-]+/actions/runs/[0-9]+' | head -1 || true)
    echo "$sha $ref $run" >> "$WORK/claims"
  done < "$WORK/bundles"

  if [ "$(sort -u "$WORK/claims" | wc -l)" -eq 1 ]; then
    read -r SOURCE_SHA SOURCE_REF BUILD_RUN_URL < "$WORK/claims"
  else
    warn "the signatures of ${IMAGE_PATH}@${IMAGE_DIGEST} name $(sort -u "$WORK/claims" | wc -l) different builds, so run.json does not say which commit it was built from"
  fi
fi

# A pull request's build runs on the merge commit, so the run's head_sha is the commit of the
# branch that was built.
if [ -n "$BUILD_RUN_URL" ]; then
  if ! HEAD_SHA=$(gh api "repos/${SOURCE_REPOSITORY}/actions/runs/${BUILD_RUN_URL##*/}" --jq .head_sha); then
    HEAD_SHA=""
    warn "could not read the build run ${BUILD_RUN_URL}, so its head commit is not recorded"
  fi
fi
