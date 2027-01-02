# shellcheck shell=bash

terraform_folders_of() {
  local path folder
  for path in "$@"; do
    if [ -d "$path" ]; then folder="${path%/}"; else folder="$(dirname "$path")"; fi
    folder="${folder%%/tests/*}"
    printf '%s\n' "${folder%/tests}"
  done | LC_ALL=C sort -u
}

terraform_folders_with_tf_files_of() {
  local dir
  while IFS= read -r dir; do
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
  retry_download tofu -chdir="$dir" init "${init_args[@]}"
}

has_terraform_tests() {
  compgen -G "$1/tests/*.tftest.hcl" > /dev/null
}

terraform_test_offline() {
  TF_VAR_state_encryption_key="only-for-the-tests" tofu -chdir="$1" test -no-color
}
