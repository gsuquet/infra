# shellcheck shell=bash

# shellcheck source=.mise/tasks/_lib/cluster-check.sh
source .mise/tasks/_lib/cluster-check.sh

image=busybox:1.37.0@sha256:a7dbc319b1438115a207e11930dc4bb3e643dcb3ec0bdd694bb36cd8fad289ec

agent_on() {
  kubectl get pods --namespace "$NAMESPACE" --selector k8s-app=cilium --field-selector "spec.nodeName=$1" \
    --output jsonpath='{.items[0].metadata.name}'
}

agent() {
  kubectl exec --namespace "$NAMESPACE" "$1" --container cilium-agent -- "${@:2}"
}

wait_for_the_agents() {
  kubectl rollout status --namespace "$NAMESPACE" daemonset/cilium --timeout="$(remaining_seconds)s" > /dev/null \
    || fail "daemonset/cilium in $NAMESPACE has not rolled out every agent"
}

schedulable_nodes() {
  kubectl get nodes --output json | jq -r '.items[]
    | select((.spec.unschedulable // false | not)
      and ([.spec.taints // [] | .[] | select(.effect == "NoSchedule" or .effect == "NoExecute")] | length == 0))
    | .metadata.name'
}

pod() {
  local name="$1" node="$2" command="$3"
  cat << EOF
apiVersion: v1
kind: Pod
metadata:
  name: $name
  namespace: ${check_namespace:?}
  labels:
    app.kubernetes.io/name: $name
spec:
  nodeSelector:
    kubernetes.io/hostname: $node
  restartPolicy: Never
  automountServiceAccountToken: false
  securityContext:
    runAsNonRoot: true
    runAsUser: 65534
    runAsGroup: 65534
    seccompProfile:
      type: RuntimeDefault
  containers:
    - name: $name
      image: $image
      command: ["sh", "-c", "$command"]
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

kind_node_network() {
  docker inspect --format '{{range $name, $_ := .NetworkSettings.Networks}}{{$name}}{{"\n"}}{{end}}' "$1" | head -n 1
}

kind_node_image() {
  docker inspect --format '{{.Config.Image}}' "$1"
}
