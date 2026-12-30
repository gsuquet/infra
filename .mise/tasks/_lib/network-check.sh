# shellcheck shell=bash

# shellcheck source=.mise/tasks/_lib/cluster-check.sh
source .mise/tasks/_lib/cluster-check.sh

check_namespace="$COMPONENT-check-network"
probe=network-check
image=busybox:1.37.0@sha256:a7dbc319b1438115a207e11930dc4bb3e643dcb3ec0bdd694bb36cd8fad289ec
api_server=kubernetes.default.svc
unlisted_host=example.com
https_port=443
connect_seconds=5
exec_seconds=$((connect_seconds + 10))
clean_up_seconds=30

before_the_deadline() {
  [ "$SECONDS" -lt "$deadline" ] || fail "the check ran out of its $CHECK_TIMEOUT_SECONDS seconds before $*"
}

delete_the_probes() {
  kubectl delete pod --namespace "$NAMESPACE" "$probe" --ignore-not-found --wait=true \
    --timeout="$(remaining_seconds "$clean_up_seconds")s" --request-timeout="$(remaining_seconds "$clean_up_seconds")s" > /dev/null
  kubectl delete namespace "$check_namespace" --ignore-not-found --wait=true \
    --timeout="$(remaining_seconds "$clean_up_seconds")s" --request-timeout="$(remaining_seconds "$clean_up_seconds")s" > /dev/null
}

probe_pod() {
  cat << EOF
apiVersion: v1
kind: Pod
metadata:
  name: $probe
  namespace: $1
  labels:
    app.kubernetes.io/name: $probe
spec:
  restartPolicy: Never
  automountServiceAccountToken: false
  terminationGracePeriodSeconds: 1
  securityContext:
    runAsNonRoot: true
    runAsUser: 65534
    runAsGroup: 65534
    seccompProfile:
      type: RuntimeDefault
  containers:
    - name: $probe
      image: $image
      command: ["sleep", "3600"]
      resources:
        requests:
          cpu: 10m
          memory: 16Mi
        limits:
          memory: 32Mi
      securityContext:
        allowPrivilegeEscalation: false
        readOnlyRootFilesystem: true
        capabilities:
          drop: ["ALL"]
EOF
}

start_the_probes() {
  delete_the_probes
  trap delete_the_probes EXIT
  kubectl create namespace "$check_namespace" --request-timeout="$(remaining_seconds)s" > /dev/null
  kubectl label namespace "$check_namespace" pod-security.kubernetes.io/enforce=restricted --request-timeout="$(remaining_seconds)s" > /dev/null
  probe_pod "$check_namespace" | kubectl apply --filename - --request-timeout="$(remaining_seconds)s" > /dev/null
  probe_pod "$NAMESPACE" | kubectl apply --filename - --request-timeout="$(remaining_seconds)s" > /dev/null
  kubectl wait --namespace "$check_namespace" --for=condition=Ready --timeout="$(remaining_seconds)s" "pod/$probe" > /dev/null \
    || fail "the probe pod in $check_namespace is not Ready"
  kubectl wait --namespace "$NAMESPACE" --for=condition=Ready --timeout="$(remaining_seconds)s" "pod/$probe" > /dev/null \
    || fail "the probe pod in $NAMESPACE is not Ready"
}

probe_reaches() {
  before_the_deadline "probing $2:$3 from $1"
  kubectl exec --namespace "$1" "$probe" --request-timeout="${exec_seconds}s" -- \
    nc -z -w "$connect_seconds" "$2" "$3" < /dev/null > /dev/null 2>&1
}

expect_probe_reaches() {
  probe_reaches "$1" "$2" "$3" || fail "the probe pod in $1 cannot reach $2:$3, which it must: $4"
  printf 'reached %s:%s from %s\n' "$2" "$3" "$1"
}

expect_probe_denied() {
  ! probe_reaches "$1" "$2" "$3" || fail "the probe pod in $1 reached $2:$3, which the network policies of $NAMESPACE must deny"
  printf 'denied %s:%s from %s\n' "$2" "$3" "$1"
}

expect_the_check_namespace_to_reach_the_api_server_and_the_internet() {
  expect_probe_reaches "$check_namespace" "$api_server" "$https_port" "without it, a denial cannot be told from a broken pod network"
  expect_probe_reaches "$check_namespace" "$unlisted_host" "$https_port" "without it, a denial cannot be told from a host that is down"
}
