#!/bin/sh
set -eu

run=/run/mosquitto

inputs() {
  cat /tls/tls.crt /tls/tls.key /mosquitto/config/mosquitto.conf /mosquitto/config/acl /mosquitto/config/broker.sh /users/* 2>/dev/null | sha256sum
}

case "$1" in
  unchanged)
    [ "$(inputs)" = "$(cat "$run/inputs")" ]
    ;;
  start)
    umask 077
    rm -f "$run/inputs" "$run/passwd" "$run/acl" "$run/tls.crt" "$run/tls.key"
    inputs > "$run/inputs"
    touch "$run/passwd"
    for user in /users/*; do
      [ -f "$user" ] || continue
      rm -f "$run/user"
      mosquitto_passwd -H sha512-pbkdf2 -I "$PASSWORD_ITERATIONS" -c -b "$run/user" "${user##*/}" "$(cat "$user")"
      cat "$run/user" >> "$run/passwd"
    done
    rm -f "$run/user"
    chmod 0400 "$run/passwd"
    install -m 0400 /mosquitto/config/acl "$run/acl"
    install -m 0400 /tls/tls.crt "$run/tls.crt"
    install -m 0400 /tls/tls.key "$run/tls.key"
    exec mosquitto -c /mosquitto/config/mosquitto.conf
    ;;
esac
