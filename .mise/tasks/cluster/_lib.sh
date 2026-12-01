# shellcheck shell=bash

ROOT_APPLICATION="argo-cd-apps"
ARGOCD_NAMESPACE="argocd"
terraform_command="${TERRAFORM:-terraform}"

cluster_root() {
  local dir="clusters/$1"
  [ -f "$dir/main.tf" ] || {
    log_error "$dir is not a cluster root"
    exit 1
  }
  printf '%s\n' "$dir"
}

cluster_file() {
  local file="gitops/clusters/$1/cluster.yaml"
  [ -f "$file" ] || {
    log_error "$file is missing"
    exit 1
  }
  printf '%s\n' "$file"
}

cluster_kubeconfig() {
  local root path
  root="$(cluster_root "$1")"
  path="$("$terraform_command" -chdir="$root" output -raw kubeconfig_path 2> /dev/null)" || {
    log_error "$root has no kubeconfig_path output: create the cluster first (mise run cluster:up $1)"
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
  kubectl get application --namespace "$ARGOCD_NAMESPACE" "$ROOT_APPLICATION" > /dev/null 2>&1
}
