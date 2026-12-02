# shellcheck shell=bash

expected_error_file=expected-error

expected_error_of() {
  local file="$1/$expected_error_file" message
  if [ ! -f "$file" ]; then
    log_error "$1: has no $expected_error_file"
    return 1
  fi
  message="$(head -n 1 "$file")"
  if [ "$(grep -c '' "$file")" -ne 1 ] || [ -z "${message//[[:space:]]/}" ]; then
    log_error "$file: must hold the expected error on exactly one non-blank line"
    return 1
  fi
  printf '%s\n' "$message"
}

rejection_cases_of() {
  local root="$1" folder unexpected=0
  shift
  for folder in "$root"/*/; do
    [ -d "$folder" ] || continue
    folder="${folder%/}"
    if [ -e "$folder/$expected_error_file" ]; then
      printf '%s\n' "$folder"
    elif ! printf '%s\n' "$@" | grep -qxF -- "$(basename "$folder")"; then
      log_error "$folder: a case of $root needs an $expected_error_file${1:+, unless it is one of: $*}"
      unexpected=1
    fi
  done
  return "$unexpected"
}

run_the_task_on_each_case_of() {
  local root="$1" task="$2" folder cases=0 failed=""
  for folder in "$root"/*/; do
    [ -d "$folder" ] || continue
    folder="${folder%/}"
    cases=$((cases + 1))
    log_info "$task: running the case $folder"
    mise run "$task" "$PWD/$folder" < /dev/null || failed+=" $folder"
  done
  if [ "$cases" -eq 0 ]; then
    log_error "$task: $root holds no case"
    return 1
  fi
  if [ -n "$failed" ]; then
    log_error "$task: failed on${failed}"
    return 1
  fi
  log_info "$task: passed on the $cases case(s) of $root"
}

refuse_the_case_folders_not_run_by() {
  local task="$1" namespace="$2" folder run_folders="" unknown=0
  shift 2
  if [ "$#" -gt 0 ]; then run_folders="$(printf '%s\n' "${@%/}")"; fi
  for folder in "tests/$namespace"/*/ gitops/components/*/tests/"$namespace"/*/; do
    [ -d "$folder" ] || continue
    folder="${folder%/}"
    if ! grep -qxF -- "$folder" <<< "$run_folders"; then
      log_error "$folder: $task runs no such case, so it would never run"
      unknown=1
    fi
  done
  return "$unknown"
}

existing_case_folder() {
  local folder
  folder="$(path_from_the_caller_directory "${1%/}")"
  if [ ! -d "$folder" ]; then
    log_error "$1: no such case folder"
    return 1
  fi
  printf '%s\n' "$folder"
}
