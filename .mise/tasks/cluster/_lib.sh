# shellcheck shell=bash

ARGOCD_NAMESPACE="argocd"
terraform_command="${TERRAFORM:-terraform}"
kubectl_command="${KUBECTL:-kubectl}"
pass_cli_command="${PASS_CLI:-pass-cli}"

cluster_root() {
  local dir="clusters/$1"
  [ -f "$dir/main.tf" ] || {
    log_error "$dir is not a cluster root"
    exit 1
  }
  printf '%s\n' "$dir"
}

state_credentials_of() {
  printf '%s/pass/state.env\n' "$1"
}

needs_state_credentials() {
  [ -f "$(state_credentials_of "$1")" ]
}

terraform_in() {
  local root="$1"
  shift
  if needs_state_credentials "$root"; then
    "$pass_cli_command" run --env-file "$(state_credentials_of "$root")" -- "$terraform_command" -chdir="$root" "$@"
  else
    "$terraform_command" -chdir="$root" "$@"
  fi
}

cluster_file() {
  local file="clusters/$1/cluster.yaml"
  [ -f "$file" ] || {
    log_error "$file is missing"
    exit 1
  }
  printf '%s\n' "$file"
}

cluster_kubeconfig() {
  local root path
  root="$(cluster_root "$1")"
  path="$(terraform_in "$root" output -raw kubeconfig_path 2> /dev/null)" || {
    if needs_state_credentials "$root"; then
      log_error "$root has no kubeconfig_path output, or $pass_cli_command cannot read $(state_credentials_of "$root"): log in with $pass_cli_command login, or create the cluster first (mise run cluster:up $1)"
    else
      log_error "$root has no kubeconfig_path output: create the cluster first (mise run cluster:up $1)"
    fi
    exit 1
  }
  case "$path" in
    /*) ;;
    *) path="$root/$path" ;;
  esac
  [ -f "$path" ] || {
    log_error "kubeconfig $path does not exist"
    exit 1
  }
  printf '%s\n' "$path"
}

bootstrapped() {
  "$kubectl_command" get application --namespace "$ARGOCD_NAMESPACE" "$ROOT_APPLICATION" > /dev/null 2>&1
}

component_check_folders() {
  local catalog="$1" component="$2" folder malformed=0
  for folder in "$catalog/$component/tests/cluster"/*/; do
    [ -d "$folder" ] || continue
    folder="${folder%/}"
    if [ -f "$folder/check" ] && [ -x "$folder/check" ]; then
      printf '%s\n' "$folder"
    else
      log_error "$folder: a cluster check of $component needs an executable check file"
      malformed=1
    fi
  done
  return "$malformed"
}
