#!/usr/bin/env bash

set -euo pipefail
[ -n "${RUNNER_DEBUG+set}" ] && set -x

ARCH=$("$GITHUB_ACTION_PATH/../.scripts/actions/get_architecture.sh")
cp "$GITHUB_ACTION_PATH/../configs/curlrc" "$XDG_CONFIG_HOME/curlrc"

echo "::group::Install k3d"
curl --config "$XDG_CONFIG_HOME/curlrc" -o /tmp/k3d "https://github.com/k3d-io/k3d/releases/download/${K3D_VERSION}/k3d-linux-${ARCH}"
if [ -n "${K3D_SHA256:-}" ]; then
  echo "${K3D_SHA256}  /tmp/k3d" | sha256sum -c -
fi
sudo install -m 755 -t /usr/local/bin /tmp/k3d
rm -rf /tmp/k3d

k3d version
echo "::endgroup::"
