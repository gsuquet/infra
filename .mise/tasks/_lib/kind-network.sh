# shellcheck shell=bash

kind_network_declaration=.mise/tasks/_lib/kind-network.sh
kind_network=kind
kind_network_subnet=172.18.0.0/16

ipv4_number() {
  local address="$1" octet number=0 rest
  local octet_pattern='(0|[1-9][0-9]{0,2})'
  [[ "$address" =~ ^$octet_pattern\.$octet_pattern\.$octet_pattern\.$octet_pattern$ ]] || return 1
  rest="$address."
  while [ -n "$rest" ]; do
    octet="${rest%%.*}"
    rest="${rest#*.}"
    [ "$octet" -le 255 ] || return 1
    number=$((number * 256 + octet))
  done
  printf '%s\n' "$number"
}

ipv4_range_of() {
  local block="$1" first last prefix size
  case "$block" in
    */*)
      prefix="${block#*/}"
      [[ "$prefix" =~ ^(0|[1-9][0-9]?)$ ]] && [ "$prefix" -le 32 ] || return 1
      first="$(ipv4_number "${block%/*}")" || return 1
      size=$((1 << (32 - prefix)))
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

ipv4_block_within() {
  local inner outer inner_first inner_last outer_first outer_last
  inner="$(ipv4_range_of "$1")" && outer="$(ipv4_range_of "$2")" || return 1
  read -r inner_first inner_last <<< "$inner"
  read -r outer_first outer_last <<< "$outer"
  [ "$outer_first" -le "$inner_first" ] && [ "$inner_last" -le "$outer_last" ]
}

ipv4_blocks_overlap() {
  local one other one_first one_last other_first other_last
  one="$(ipv4_range_of "$1")" && other="$(ipv4_range_of "$2")" || return 1
  read -r one_first one_last <<< "$one"
  read -r other_first other_last <<< "$other"
  [ "$one_first" -le "$other_last" ] && [ "$other_first" -le "$one_last" ]
}

within_the_kind_network() {
  ipv4_block_within "$1" "$kind_network_subnet"
}

kind_pool_blocks_of() {
  local catalog="$1" file="$2" cluster_target="$3" availability="$4" sources layer layers=()
  sources="$catalog/cilium/sources"
  yq -e '.components // [] | any_c(.name == "cilium")' "$file" > /dev/null 2>&1 || return 0
  for layer in "$sources/values.yaml" "$sources/values-$cluster_target.yaml" "$sources/values-$availability.yaml"; do
    [ -f "$layer" ] && layers+=("$layer")
  done
  # shellcheck disable=SC2016
  yq ea '(. // {}) as $layer ireduce ({}; . * $layer)
    | .loadBalancerIPPool.blocks // [] | .[]
    | (.cidr // ((.start // "") + "-" + (.stop // "")))' \
    ${layers[@]+"${layers[@]}"} <(yq '.components[] | select(.name == "cilium") | .values // {}' "$file")
}

kind_pool_refusals() {
  local catalog="$1" file="$2" cluster_target availability blocks block
  cluster_target="$(target_of "$file")" || return 1
  [ "$cluster_target" = kind ] || return 0
  availability="$(availability_of "$file")" || return 1
  blocks="$(kind_pool_blocks_of "$catalog" "$file" "$cluster_target" "$availability")" || {
    log_error "$file: cannot read the loadBalancerIPPool blocks of its cilium values"
    return 1
  }
  while IFS= read -r block; do
    [ -n "$block" ] || continue
    if ! ipv4_range_of "$block" > /dev/null; then
      printf '%s: the cilium loadBalancerIPPool block %s is neither an IPv4 CIDR nor an IPv4 start and stop, without leading zeros\n' "$file" "$block"
    elif ! within_the_kind_network "$block"; then
      printf '%s: the cilium loadBalancerIPPool block %s lies outside %s, the subnet of the %s Docker network that %s declares: move the block inside it, above the addresses Docker gives the nodes\n' \
        "$file" "$block" "$kind_network_subnet" "$kind_network" "$kind_network_declaration"
    fi
  done <<< "$blocks"
}
