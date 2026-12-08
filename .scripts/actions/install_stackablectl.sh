#!/usr/bin/env bash

set -euo pipefail
[ -n "${RUNNER_DEBUG+set}" ] && set -x

ARCH=$(uname -m)
cp "$GITHUB_ACTION_PATH/../configs/curlrc" "$XDG_CONFIG_HOME/curlrc"
# Renovate tracks the release tag, which is the version with this prefix.
STACKABLECTL_VERSION="${STACKABLECTL_VERSION#stackablectl-}"

if [ "$STACKABLECTL_VERSION" == "latest" ]; then
  curl --config "$XDG_CONFIG_HOME/curlrc" -o /tmp/stackablectl "https://github.com/stackabletech/stackable-cockpit/releases/latest/download/stackablectl-${ARCH}-unknown-linux-gnu"
else
  curl --config "$XDG_CONFIG_HOME/curlrc" -o /tmp/stackablectl "https://github.com/stackabletech/stackable-cockpit/releases/download/stackablectl-${STACKABLECTL_VERSION}/stackablectl-${ARCH}-unknown-linux-gnu"
fi

if [ -n "${STACKABLECTL_SHA256:-}" ]; then
  echo "${STACKABLECTL_SHA256}  /tmp/stackablectl" | sha256sum -c -
fi

sudo install -m 755 -t /usr/local/bin /tmp/stackablectl
rm -rf /tmp/stackablectl
