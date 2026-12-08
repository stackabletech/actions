#!/usr/bin/env bash
# Builds the arguments for `jig run` from the inputs of run-jig-test and prints them NUL-separated,
# so the caller reads them with `mapfile -d ''` and no value is ever word-split or evaluated.
#
# Inputs (environment):
#   JIG_CASE      a case name, or empty for every case
#   JIG_PRESET    a preset name, or empty
#   JIG_RELEASE   an SDP release such as 26.11, or `dev`, or empty
#   JIG_ARGS      a JSON array of strings with further flags, or empty. Only the flags in ALLOWED
#                 are accepted, as `--flag value` (two elements) or `--flag=value`.
#   JIG_OPERATOR  the operator under test as `name=version`, or empty. Left out when JIG_ARGS
#                 already names that operator with `--operator`.
#
# Flags missing from ALLOWED are refused, so a dispatch cannot write files, send traces, or pick
# another suite or cluster (`--report-*`, `--dump-dir`, `--otlp`, `--config`, `--test-directory`,
# `--context`).

set -euo pipefail

# Flag -> 1 when it takes a value, 0 when it does not.
declare -A ALLOWED=(
  [--set]=1 [--add]=1 [--image]=1
  [--all]=0
  [--operator]=1 [--skip-operator]=1 [--skip-release]=0
  [--shard]=1 [--parallel]=1 [--repeat]=1 [--fail-fast]=0
  [--timeout]=1 [--max-timeout]=1 [--poll-interval]=1
  [--cleanup]=1 [--verbose]=0
)

NAME_PATTERN='^[a-z0-9][a-z0-9_-]*$'
# Covers dimension pairs (`a=b,c=d`), operator specs (`secret=0.0.0-pr434`), image references
# (`oci.stackable.tech/sdp/hbase:2.6.3-stackable0.0.0-dev@sha256:...`), shards (`1/4`) and
# durations (`10m`). No whitespace, quotes or shell metacharacters.
VALUE_PATTERN='^[A-Za-z0-9._:/@=,+-]+$'
OPERATOR_PATTERN='^[a-z0-9][a-z0-9-]*=[0-9A-Za-z][0-9A-Za-z.+-]*$'

fail() {
  echo "::error title=Invalid jig input::$1" >&2
  exit 1
}

args=()

if [ -n "${JIG_CASE:-}" ]; then
  [[ "$JIG_CASE" =~ $NAME_PATTERN ]] || fail "case '$JIG_CASE' is not a case name"
  args+=(--case "$JIG_CASE")
fi

if [ -n "${JIG_PRESET:-}" ]; then
  [[ "$JIG_PRESET" =~ $NAME_PATTERN ]] || fail "preset '$JIG_PRESET' is not a preset name"
  args+=(--preset "$JIG_PRESET")
fi

if [ -n "${JIG_RELEASE:-}" ]; then
  [[ "$JIG_RELEASE" =~ ^([0-9]{2}\.[0-9]{1,2}|dev)$ ]] || fail "release '$JIG_RELEASE' is not an SDP release such as 26.11"
  args+=(--release "$JIG_RELEASE")
fi

extra=()
if [ -n "${JIG_ARGS:-}" ]; then
  jq -e 'type == "array" and all(.[]; type == "string")' <<<"$JIG_ARGS" >/dev/null 2>&1 \
    || fail "jig_args has to be a JSON array of strings"
  mapfile -d '' extra < <(jq -j '.[] | ., "\u0000"' <<<"$JIG_ARGS")
fi

operator_overridden=false
JIG_OPERATOR="${JIG_OPERATOR:-}"
self_name="${JIG_OPERATOR%%=*}"

check_value() {
  local flag="$1" value="$2"
  [[ "$value" =~ $VALUE_PATTERN ]] || fail "value '$value' of $flag has characters jig_args does not accept"
  if [[ "$flag" == "--operator" ]]; then
    [[ "$value" =~ $OPERATOR_PATTERN ]] || fail "--operator '$value' is not name=version"
    [[ -n "${JIG_OPERATOR:-}" && "${value%%=*}" == "$self_name" ]] && operator_overridden=true
  fi
  return 0
}

# Each element of jig_args is a flag from ALLOWED, followed by its value when it takes one.
i=0
while [ "$i" -lt "${#extra[@]}" ]; do
  element="${extra[$i]}"
  flag="${element%%=*}"
  [[ -n "${ALLOWED[$flag]+set}" ]] || fail "'$flag' is not a flag jig_args accepts"
  if [[ "${ALLOWED[$flag]}" == 1 ]]; then
    if [[ "$element" == *=* ]]; then
      value="${element#*=}"
    else
      i=$((i + 1))
      [ "$i" -lt "${#extra[@]}" ] || fail "$flag needs a value"
      value="${extra[$i]}"
    fi
    check_value "$flag" "$value"
    args+=("$flag" "$value")
  else
    [[ "$element" == "$flag" ]] || fail "$flag takes no value"
    args+=("$flag")
  fi
  i=$((i + 1))
done

if [ -n "${JIG_OPERATOR:-}" ] && ! $operator_overridden; then
  [[ "$JIG_OPERATOR" =~ $OPERATOR_PATTERN ]] || fail "operator under test '$JIG_OPERATOR' is not name=version"
  args+=(--operator "$JIG_OPERATOR")
fi

if [ "${#args[@]}" -gt 0 ]; then
  printf '%s\0' "${args[@]}"
fi
