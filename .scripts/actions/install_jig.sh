#!/usr/bin/env bash

set -euo pipefail
[ -n "${RUNNER_DEBUG+set}" ] && set -x

ARCH=$(uname -m)
cp "$GITHUB_ACTION_PATH/../configs/curlrc" "$XDG_CONFIG_HOME/curlrc"
# Renovate tracks the release tag, which is the version with this prefix.
JIG_VERSION="${JIG_VERSION#jig-}"

echo "::group::Install jig"
curl --config "$XDG_CONFIG_HOME/curlrc" -o /tmp/jig "https://github.com/stackabletech/jig/releases/download/jig-${JIG_VERSION}/jig-${ARCH}-unknown-linux-musl"
if [ -n "${JIG_SHA256:-}" ]; then
  echo "${JIG_SHA256}  /tmp/jig" | sha256sum -c -
fi
sudo install -m 755 -t /usr/local/bin /tmp/jig
rm -rf /tmp/jig

jig --version
echo "::endgroup::"
