# shellcheck shell=bash

deadline=$((SECONDS + CHECK_TIMEOUT_SECONDS))

fail() {
  printf '%s\n' "$*" >&2
  exit 1
}

remaining_seconds() {
  local left=$((deadline - SECONDS))
  [ "$left" -gt "${1:-0}" ] || left="${1:-1}"
  [ "$left" -gt 0 ] || left=1
  printf '%s\n' "$left"
}

delete_the_check_namespace() {
  kubectl delete namespace "${check_namespace:?}" --ignore-not-found --wait=true --timeout=120s > /dev/null
}
