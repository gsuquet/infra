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
