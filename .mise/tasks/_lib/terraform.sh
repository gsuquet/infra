# shellcheck shell=bash

terraform_folders_of() {
  local path folder
  for path in "$@"; do
    if [ -d "$path" ]; then folder="${path%/}"; else folder="$(dirname "$path")"; fi
    folder="${folder%%/tests/*}"
    printf '%s\n' "${folder%/tests}"
  done | LC_ALL=C sort -u
}

terraform_test_cases=tests/terraform

terraform_folders_with_tf_files_of() {
  local dir
  while IFS= read -r dir; do
    [[ "$dir" != "$terraform_test_cases"/* ]] || continue
    if compgen -G "$dir/*.tf" > /dev/null; then printf '%s\n' "$dir"; fi
  done < <(terraform_folders_of "$@")
}

terraform_fmt_targets_of() {
  printf '%s\n' "$1"
  if [ -d "$1/tests" ]; then printf '%s\n' "$1/tests"; fi
}

has_committed_lock_file() {
  git ls-files --error-unmatch -- "$1/.terraform.lock.hcl" > /dev/null 2>&1
}

use_a_fresh_terraform_data_dir_in() {
  TF_DATA_DIR="$(mktemp -d "$1/XXXXXX")"
  export TF_DATA_DIR
}

terraform_init_without_backend() {
  local dir="$1" lock_file="$2" init_args=(-backend=false -input=false -no-color)
  if [ "$lock_file" = readonly ] && has_committed_lock_file "$dir"; then
    init_args+=(-lockfile=readonly)
  fi
  retry_download terraform -chdir="$dir" init "${init_args[@]}"
}

terraform_test_files_in() {
  find -L "$1" -name .terraform -prune -o ! -type d \( -name '*.tftest.hcl' -o -name '*.tftest.json' \) -print | LC_ALL=C sort
}

has_terraform_tests() {
  [ -n "$(terraform_test_files_in "$1")" ]
}

escapes_from_the_mocks_in() {
  yq -p hcl -o json '.' "$1" | jq -r '
    (select(has("provider")) | "has a provider block"),
    (.mock_provider // {} | to_entries[] | select(.value | has("alias")) | "has an alias in the mock_provider \(.key)"),
    (.run // {} | to_entries[] | select(.value | has("providers")) | "sets providers in the run \(.key)"),
    (.run // {} | to_entries[] | select(.value | has("module")) | "calls another module in the run \(.key)")'
}

terraform_test_file_refusals_of() {
  local dir="$1" file escapes
  while IFS= read -r file; do
    if [ "$(dirname "$file")" != "$dir/tests" ]; then
      printf '%s: is outside %s/tests/\n' "$file" "$dir"
    elif [ "${file%.json}" != "$file" ]; then
      printf '%s: is a JSON test file, write it in HCL\n' "$file"
    elif ! escapes="$(escapes_from_the_mocks_in "$file")"; then
      printf '%s: cannot be parsed\n' "$file"
    elif [ -n "$escapes" ]; then
      printf '%s\n' "$escapes" | sed "s|^|$file: |"
    fi
  done < <(terraform_test_files_in "$dir")
}

declared_providers_of() {
  local file
  for file in "$1"/*.tf; do
    if grep -q required_providers "$file"; then yq -p hcl -o json '.terraform.required_providers // {}' "$file"; fi
  done | jq -rs 'add // {} | to_entries[]
    | (.value.source? // "hashicorp/\(.key)") as $source
    | "\(if ($source | split("/") | length) == 2 then "registry.terraform.io/" else "" end)\($source) \(.key)"'
}

terraform_provider_refusals_of() {
  local dir="$1" declared provider name file
  declared="$(declared_providers_of "$dir")" || {
    printf '%s: its required_providers cannot be parsed\n' "$dir"
    return 0
  }
  while IFS= read -r provider; do
    [ -n "$provider" ] || continue
    name="$(PROVIDER="$provider" awk '$1 == ENVIRON["PROVIDER"] { print $2 }' <<< "$declared")"
    if [ -z "$name" ]; then
      printf '%s: uses the provider %s without declaring it in required_providers\n' "$dir" "$provider"
      continue
    fi
    while IFS= read -r file; do
      yq -p hcl -o json '.' "$file" | jq -e --arg name "$name" '.mock_provider // {} | has($name)' > /dev/null \
        || printf '%s: has no mock_provider "%s"\n' "$file" "$name"
    done < <(terraform_test_files_in "$dir")
  done < <(providers_installed_by_init)
}

providers_installed_by_init() {
  [ -d "$TF_DATA_DIR/providers" ] || return 0
  (cd "$TF_DATA_DIR/providers" && find . -mindepth 3 -maxdepth 3 | sed 's|^\./||' | LC_ALL=C sort)
}

pass_without_refusals() {
  local refusal
  [ -n "$1" ] || return 0
  while IFS= read -r refusal; do log_error "$refusal"; done <<< "$1"
  return 1
}

terraform_test_files_stay_on_the_mocks() {
  pass_without_refusals "$(terraform_test_file_refusals_of "$1")"
}

terraform_test_offline() {
  pass_without_refusals "$(terraform_provider_refusals_of "$1")" || return 1
  terraform_test_without_network_nor_credentials "$1"
}

terraform_test_without_network_nor_credentials() {
  local dir="$1" closed_port=127.0.0.1:1 home status=0
  home="$(mktemp -d)"
  env -i \
    HOME="$home" \
    TF_DATA_DIR="$TF_DATA_DIR" \
    CHECKPOINT_DISABLE=1 \
    HTTPS_PROXY="http://$closed_port" \
    HTTP_PROXY="http://$closed_port" \
    ALL_PROXY="http://$closed_port" \
    DOCKER_HOST="tcp://$closed_port" \
    KUBECONFIG="$home/no-kubeconfig" \
    "$(command -v terraform)" -chdir="$dir" test -no-color || status=$?
  rm -rf "$home"
  return "$status"
}
