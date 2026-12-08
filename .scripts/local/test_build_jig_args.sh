#!/usr/bin/env bash
# Runs .scripts/actions/build_jig_args.sh against inputs it has to accept and inputs it has to refuse.

set -euo pipefail

SCRIPT="$(dirname "$0")/../actions/build_jig_args.sh"
failures=0

# Prints the arguments one per line, or `refused` when the script exits non-zero.
run() {
  env -i PATH="$PATH" "$@" "$SCRIPT" 2>/dev/null | tr '\0' '\n' || echo refused
}

expect() {
  local name="$1" expected="$2"
  shift 2
  local actual
  actual=$(run "$@")
  if [ "$actual" != "$expected" ]; then
    echo "FAIL $name"
    echo "  expected: $(echo "$expected" | paste -sd ' ')"
    echo "  actual:   $(echo "$actual" | paste -sd ' ')"
    failures=$((failures + 1))
  fi
}

expect "no inputs" ""
expect "case, preset, release and operator" "$(printf '%s\n' --case zk-smoke --preset quick --release 26.11 --operator zookeeper=0.0.0-pr1)" \
  JIG_CASE=zk-smoke JIG_PRESET=quick JIG_RELEASE=26.11 JIG_OPERATOR=zookeeper=0.0.0-pr1
expect "flag and value as two elements" "$(printf '%s\n' --set zookeeper=3.9.5)" \
  JIG_ARGS='["--set", "zookeeper=3.9.5"]'
expect "flag=value" "$(printf '%s\n' --repeat 3)" \
  JIG_ARGS='["--repeat=3"]'
expect "flag without value" "$(printf '%s\n' --fail-fast)" \
  JIG_ARGS='["--fail-fast"]'
expect "--operator for the operator under test replaces it" "$(printf '%s\n' --operator zookeeper=26.11.0)" \
  JIG_OPERATOR=zookeeper=0.0.0-pr1 JIG_ARGS='["--operator", "zookeeper=26.11.0"]'
expect "--operator for another operator adds to it" "$(printf '%s\n' --operator secret=0.0.0-dev --operator zookeeper=0.0.0-pr1)" \
  JIG_OPERATOR=zookeeper=0.0.0-pr1 JIG_ARGS='["--operator", "secret=0.0.0-dev"]'

expect "flag outside the allowlist" refused JIG_ARGS='["--dump-dir", "/tmp/x"]'
expect "flag=value outside the allowlist" refused JIG_ARGS='["--report-json=/tmp/x"]'
expect "--otlp" refused JIG_ARGS='["--otlp", "http://example.com"]'
expect "--context" refused JIG_ARGS='["--context", "prod"]'
expect "a value with a space" refused JIG_ARGS='["--set", "a=b c"]'
# shellcheck disable=SC2016 # the $(...) is the input under test
expect "a value with a shell metacharacter" refused JIG_ARGS='["--set", "a=$(id)"]'
expect "a value with a newline" refused JIG_ARGS='["--set", "a=b\nc"]'
expect "a flag missing its value" refused JIG_ARGS='["--set"]'
expect "a value on a flag that takes none" refused JIG_ARGS='["--fail-fast=yes"]'
expect "a positional argument" refused JIG_ARGS='["zk-smoke"]'
expect "not an array" refused JIG_ARGS='"--set a=b"'
expect "an array with a number" refused JIG_ARGS='["--repeat", 3]'
expect "--operator not name=version" refused JIG_ARGS='["--operator", "zookeeper"]'
expect "a case name with a slash" refused JIG_CASE=../x
expect "a release that is not one" refused JIG_RELEASE=26.11.0

if [ "$failures" -gt 0 ]; then
  echo "$failures failed"
  exit 1
fi
