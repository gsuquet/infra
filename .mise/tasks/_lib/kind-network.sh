# shellcheck shell=bash

kind_network_declaration=.mise/tasks/_lib/kind-network.sh
kind_network=kind
kind_network_subnet=172.18.0.0/16

ipv4_number() {
  local address="$1" octet number=0 rest
  [[ "$address" =~ ^[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}$ ]] || return 1
  rest="$address."
  while [ -n "$rest" ]; do
    octet="${rest%%.*}"
    rest="${rest#*.}"
    [ "$((10#$octet))" -le 255 ] || return 1
    number=$((number * 256 + 10#$octet))
  done
  printf '%s\n' "$number"
}

ipv4_range_of() {
  local block="$1" first last prefix size
  case "$block" in
    */*)
      prefix="${block#*/}"
      [[ "$prefix" =~ ^[0-9]{1,2}$ ]] && [ "$((10#$prefix))" -le 32 ] || return 1
      first="$(ipv4_number "${block%/*}")" || return 1
      size=$((1 << (32 - 10#$prefix)))
      first=$((first / size * size))
      last=$((first + size - 1))
      ;;
    *-*)
      first="$(ipv4_number "${block%%-*}")" || return 1
      last="$(ipv4_number "${block#*-}")" || return 1
      [ "$first" -le "$last" ] || return 1
      ;;
    *) return 1 ;;
  esac
  printf '%s %s\n' "$first" "$last"
}

within_the_kind_network() {
  local block_first block_last network_first network_last
  read -r block_first block_last <<< "$(ipv4_range_of "$1")"
  read -r network_first network_last <<< "$(ipv4_range_of "$kind_network_subnet")"
  [ "$network_first" -le "$block_first" ] && [ "$block_last" -le "$network_last" ]
}

kind_pool_blocks_of() {
  local catalog="$1" file="$2" target="$3" availability="$4" sources layer layers=()
  sources="$catalog/cilium/sources"
  yq -e '.components // [] | any_c(.name == "cilium")' "$file" > /dev/null 2>&1 || return 0
  for layer in "$sources/values.yaml" "$sources/values-$target.yaml" "$sources/values-$availability.yaml"; do
    [ -f "$layer" ] && layers+=("$layer")
  done
  # shellcheck disable=SC2016
  yq ea '(. // {}) as $layer ireduce ({}; . * $layer)
    | .loadBalancerIPPool.blocks // [] | .[]
    | (.cidr // ((.start // "") + "-" + (.stop // "")))' \
    ${layers[@]+"${layers[@]}"} <(yq '.components[] | select(.name == "cilium") | .values // {}' "$file")
}

kind_pool_refusals() {
  local catalog="$1" file="$2" target availability blocks block
  target="$(target_of "$file")" || return 1
  [ "$target" = kind ] || return 0
  availability="$(availability_of "$file")" || return 1
  blocks="$(kind_pool_blocks_of "$catalog" "$file" "$target" "$availability")" || {
    log_error "$file: cannot read the loadBalancerIPPool blocks of its cilium values"
    return 1
  }
  while IFS= read -r block; do
    [ -n "$block" ] || continue
    if ! ipv4_range_of "$block" > /dev/null; then
      printf '%s: the cilium loadBalancerIPPool block %s is neither an IPv4 CIDR nor an IPv4 start and stop\n' "$file" "$block"
    elif ! within_the_kind_network "$block"; then
      printf '%s: the cilium loadBalancerIPPool block %s lies outside %s, the subnet of the %s Docker network that %s declares: move the block inside it, above the addresses Docker gives the nodes\n' \
        "$file" "$block" "$kind_network_subnet" "$kind_network" "$kind_network_declaration"
    fi
  done <<< "$blocks"
}
