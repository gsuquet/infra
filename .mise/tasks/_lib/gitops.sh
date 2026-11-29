# shellcheck shell=bash

if [ -t 2 ] && [ -z "${NO_COLOR:-}" ]; then
  _red=$'\033[0;31m' _yellow=$'\033[0;33m' _green=$'\033[0;32m' _reset=$'\033[0m'
else
  _red='' _yellow='' _green='' _reset=''
fi

log_info() { printf '%s[INFO]%s %s\n' "$_green" "$_reset" "$*" >&2; }
log_warn() { printf '%s[WARN]%s %s\n' "$_yellow" "$_reset" "$*" >&2; }
log_error() { printf '%s[ERROR]%s %s\n' "$_red" "$_reset" "$*" >&2; }

default_gitops_source() { printf '%s\n' "$PWD/gitops"; }
default_render_out() { printf '%s\n' "$PWD/rendered"; }

path_from_the_caller_directory() {
  case "$1" in
    /*) printf '%s\n' "$1" ;;
    *) printf '%s\n' "${MISE_ORIGINAL_CWD:-$PWD}/$1" ;;
  esac
}

existing_gitops_roots() {
  local root
  for root in ${GITOPS_ROOTS:-gitops testdata/gitops}; do
    [ -d "$root" ] && printf '%s\n' "$root"
  done
  return 0
}

cluster_files() {
  [ -d "$1/clusters" ] || return 0
  find "$1/clusters" -mindepth 2 -maxdepth 2 -type f -name cluster.yaml | LC_ALL=C sort
}

for_each_gitops_root() {
  local root
  while IFS= read -r root; do
    "$@" "$root" < /dev/null
  done < <(existing_gitops_roots)
}

require() {
  local cmd
  for cmd in "$@"; do
    if ! command -v "$cmd" > /dev/null 2>&1; then
      log_error "$cmd is not installed. Run 'mise install' (versions are pinned in .mise/config.toml)."
      exit 1
    fi
  done
}
