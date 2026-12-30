# shellcheck shell=bash

if [ -t 2 ] && [ -z "${NO_COLOR:-}" ]; then
  _red=$'\033[0;31m' _yellow=$'\033[0;33m' _green=$'\033[0;32m' _reset=$'\033[0m'
else
  _red='' _yellow='' _green='' _reset=''
fi

log_info() { printf '%s[INFO]%s %s\n' "$_green" "$_reset" "$*" >&2; }
log_warn() { printf '%s[WARN]%s %s\n' "$_yellow" "$_reset" "$*" >&2; }
log_error() { printf '%s[ERROR]%s %s\n' "$_red" "$_reset" "$*" >&2; }

download_attempts=3
download_first_backoff_seconds=5

retry_download() {
  local attempt=1 backoff="$download_first_backoff_seconds" output
  until output="$("$@" 2>&1)"; do
    if [ "$attempt" -ge "$download_attempts" ]; then
      printf '%s\n' "$output" >&2
      log_error "$1 failed $download_attempts times, the last error is above"
      return 1
    fi
    log_warn "$1 failed (attempt $attempt of $download_attempts), retrying in ${backoff}s: $(tail -n 1 <<< "$output")"
    sleep "$backoff"
    attempt=$((attempt + 1))
    backoff=$((backoff * 2))
  done
  printf '%s\n' "$output"
}

default_gitops_source() { printf '%s\n' "$PWD"; }
default_render_out() { printf '%s\n' "$PWD/rendered"; }

path_from_the_caller_directory() {
  case "$1" in
    /*) printf '%s\n' "$1" ;;
    *) printf '%s\n' "${MISE_ORIGINAL_CWD:-$PWD}/$1" ;;
  esac
}

cluster_schema=schemas/cluster.schema.json
component_schema=schemas/component.schema.json
export ROOT_APPLICATION="argo-cd-apps"

default_sync_wave() {
  local wave
  wave="$(yq '.properties.syncWave.default' "$component_schema")" || return 1
  [[ "$wave" =~ ^[0-9]+$ ]] || {
    log_error "$component_schema: the syncWave default '$wave' is not an integer"
    return 1
  }
  printf '%s\n' "$wave"
}

target_of() {
  local target
  target="$(yq '.target // ""' "$1")" || return 1
  if [ -z "$target" ]; then
    log_error "$1: has no target"
    return 1
  fi
  printf '%s\n' "$target"
}

availability_of() {
  local availability availabilities
  availabilities="$(yq -r '.properties.availability.enum // [] | join(" ")' "$cluster_schema")" || {
    log_error "$cluster_schema: cannot read the availabilities"
    return 1
  }
  availability="$(yq '.availability // ""' "$1")" || return 1
  if [ -z "$availability" ]; then
    availability="$(yq -r '.properties.availability.default // ""' "$cluster_schema")" || return 1
  fi
  if [ -z "$availability" ] || [[ " $availabilities " != *" $availability "* ]]; then
    log_error "$1: availability '$availability' is not one of the availabilities of $cluster_schema ($availabilities)"
    return 1
  fi
  printf '%s\n' "$availability"
}

values_layers_of() {
  local sources="$1" target="$2" availability="$3" layer
  for layer in "$sources/values.yaml" "$sources/values-$target.yaml" "$sources/values-$availability.yaml"; do
    if [ -f "$layer" ]; then printf '%s\n' "$layer"; fi
  done
}

cluster_values_of() {
  COMPONENT="$2" yq '.components[] | select(.name == strenv(COMPONENT)) | .values // {}' "$1"
}

merged_values_of() {
  local catalog="$1" cluster_file="$2" component="$3" target="$4" availability="$5" layer layers=()
  while IFS= read -r layer; do layers+=("$layer"); done < <(values_layers_of "$catalog/$component/sources" "$target" "$availability")
  # shellcheck disable=SC2016
  yq ea '(. // {}) as $layer ireduce ({}; . * $layer)' \
    ${layers[@]+"${layers[@]}"} <(cluster_values_of "$cluster_file" "$component")
}

github_app_of() {
  local schema="${2:-$cluster_schema}" app
  app="$(yq '.githubApp // ""' "$1")" || return 1
  if [ -z "$app" ]; then
    app="$(yq -r '.properties.githubApp.default // ""' "$schema")" || {
      log_error "$schema: cannot read the default GitHub App"
      return 1
    }
  fi
  if [ -z "$app" ]; then
    log_error "$1: names no githubApp, and $schema has no default"
    return 1
  fi
  printf '%s\n' "$app"
}

github_app_file() {
  printf '%s/github-apps/%s.yaml\n' "$1" "$2"
}

missing_github_app_file() {
  local file
  file="$(github_app_file "$1" "$2")"
  [ -f "$file" ] || printf "GitHub App '%s' has no %s\n" "$2" "$file"
}

seeded_secrets_of() {
  local file
  for file in "$1"/secrets/*.env; do
    if [ -f "$file" ]; then basename "$file" .env; fi
  done | LC_ALL=C sort
}

cluster_files() {
  [ -d "$1/clusters" ] || return 0
  find "$1/clusters" -mindepth 2 -maxdepth 2 -type f -name cluster.yaml | LC_ALL=C sort
}

cluster_and_github_app_of_each_cluster() {
  local cluster_file github_app
  while IFS= read -r cluster_file; do
    [ -n "$cluster_file" ] || continue
    github_app="$(github_app_of "$cluster_file")" || return 1
    printf '%s %s\n' "$(yq '.name' "$cluster_file")" "$github_app"
  done < <(cluster_files "$1")
}

auto_merges_after_an_upstream_on_a_shared_github_app() {
  local root="$1" pipeline="$2" github_apps stage upstream github_app others
  github_apps="$(cluster_and_github_app_of_each_cluster "$root")" || return 1
  # shellcheck disable=SC2016
  while read -r stage upstream; do
    [ -n "$upstream" ] || continue
    github_app="$(UPSTREAM="$upstream" awk '$1 == ENVIRON["UPSTREAM"] { print $2 }' <<< "$github_apps")"
    [ -n "$github_app" ] || continue
    others="$(UPSTREAM="$upstream" APP="$github_app" awk '$1 != ENVIRON["UPSTREAM"] && $2 == ENVIRON["APP"] { print $1 }' <<< "$github_apps")"
    [ -z "$others" ] \
      || printf "%s: stage '%s' merges automatically after '%s', whose GitHub App '%s' is also the App of %s: give '%s' its own App, or set merge: manual\n" \
        "$pipeline" "$stage" "$upstream" "$github_app" "${others//$'\n'/, }" "$upstream"
  done < <(yq '.stages[] | select(.merge == "auto") | .cluster as $stage | (.after // [])[] | $stage + " " + .' "$pipeline")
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
