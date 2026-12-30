# Move the smart home to Talos

Move Home Assistant and Zigbee2MQTT from the k3s cluster of `gsuquet/homelab` to `talos-hom-01`, with their data,
and come back to k3s if anything goes wrong. Both clusters run on `olympus`, each from its own SSD, so they never
run at the same time.

A person runs every step, from a workstation, never from `olympus`: Talos has no shell, so archives left on the
k3s SSD could not reach it. Name the cluster of every command: the context of k3s in step 1 and the way back, that of
`talos-hom-01` in steps 2 and 3.

```sh
k3s=--context=<k3s context>
talos=--context=<talos-hom-01 context>
homelab=<path to a clone of gsuquet/homelab>
homelab_trees() {
  git -C "$homelab" fetch --quiet origin main || return 1
  git -C "$homelab" rev-parse FETCH_HEAD:kubernetes/bootstrap/argo-cd FETCH_HEAD:kubernetes/projects \
    FETCH_HEAD:kubernetes/system/cloudflare FETCH_HEAD:kubernetes/applications/homeassistant \
    FETCH_HEAD:kubernetes/applications/zigbee2mqtt FETCH_HEAD:kubernetes/applications/mosquitto
}
```

The archives hold the household's data and secrets: keep them outside every repository, and delete them once Talos
has run the house for a week. The way back relies on the k3s SSD, not on the archives: leave it untouched until
then.

## Before the move day

* `talos-hom-01` has come up once from the spare SSD and passed `cluster:check` ([#190](https://github.com/gsuquet/infra/issues/190)).
* infra `main` onboards the `smart-home` tenant and enables `mosquitto`; gitops-platform `main` holds their
  promotions. The gitops-tenants pull request with the Home Assistant and Zigbee2MQTT manifests is **not** merged
  yet: it is merged after the restore, so that Argo CD does not start the apps on empty volumes.
* homelab `main` keeps the folders of `homelab_trees` unchanged until the k3s SSD is reused, and its Renovate is
  paused: the k3s Argo CD follows it with prune, and would upgrade the apps or delete the volumes that the way back
  relies on.
* No Zigbee device is paired or removed between the export and the end of the trial, so that k3s can take over
  again with its own copy.
* Home Assistant runs as a non-root user on Talos, so it cannot install the Python packages of a custom integration
  at start, as it did as root on k3s. List them on k3s, and check that the image already ships each requirement,
  or drop the integration:

    ```sh
    kubectl $k3s --namespace homeassistant exec deployment/homeassistant -- \
      sh -c 'cat /config/custom_components/*/manifest.json 2>/dev/null' | jq -r '.requirements[]?'
    ```

## 1. Export from k3s

On k3s, stop Argo CD's controllers first: self-heal would scale the apps back up, and a change in homelab could
delete them.

```sh
kubectl $k3s --namespace argocd scale deployment argocd-applicationset-controller --replicas 0
kubectl $k3s --namespace argocd scale statefulset argocd-application-controller --replicas 0
kubectl $k3s --namespace homeassistant scale deployment homeassistant zigbee2mqtt mosquitto --replicas 0
kubectl $k3s --namespace homeassistant wait --for=delete pod --selector 'app.kubernetes.io/name in (homeassistant,zigbee2mqtt,mosquitto)' --timeout 120s
homelab_trees > homelab-trees.txt && wc -l < homelab-trees.txt
```

The last command must print `6`. `homelab-trees.txt` records what the k3s Argo CD would apply
when it starts again.

Archive each volume through a pod that mounts it:

```sh
(
set -eu
for claim in homeassistant-pvc-config zigbee2mqtt-data; do
  kubectl $k3s --namespace homeassistant run "export-$claim" --image docker.io/library/busybox:1.38.0 --restart Never \
    --overrides "{\"spec\":{\"containers\":[{\"name\":\"export\",\"image\":\"docker.io/library/busybox:1.38.0\",\"command\":[\"sleep\",\"3600\"],\"volumeMounts\":[{\"name\":\"data\",\"mountPath\":\"/data\"}]}],\"volumes\":[{\"name\":\"data\",\"persistentVolumeClaim\":{\"claimName\":\"$claim\"}}]}}"
  kubectl $k3s --namespace homeassistant wait --for condition=Ready "pod/export-$claim" --timeout 120s
  kubectl $k3s --namespace homeassistant exec "export-$claim" -- tar -C /data -czf - . > "$claim.tgz"
  kubectl $k3s --namespace homeassistant delete pod "export-$claim"
done
)
gzip -t homeassistant-pvc-config.tgz && gzip -t zigbee2mqtt-data.tgz && echo complete
tar -tzf homeassistant-pvc-config.tgz | grep '\.storage/core\.config_entries$'
tar -tzf zigbee2mqtt-data.tgz | grep -cE '/(database\.db|coordinator_backup\.json)$'
tar -xzOf zigbee2mqtt-data.tgz ./configuration.yaml | grep -E '^[[:space:]]+(network_key|pan_id|ext_pan_id):' | grep -vc GENERATE
```

The loop must end without an error, and the checks must print `complete`, a path, `2`, then `3`: the network key,
PAN ID and extended PAN ID of the Zigbee network, fixed in that `configuration.yaml` rather than left to `GENERATE`.
If any check fails, the archive is wrong, or Zigbee2MQTT would form a new network: start k3s again as the way back
describes, and do not go on.

Mosquitto's data is not moved: Zigbee2MQTT publishes its state again, and the broker users come from the tenant
file.

## 2. Boot Talos and restore

Shut `olympus` down, boot it from the Talos SSD, and wait until every Application but `smart-home-home-assistant`
and `smart-home-zigbee2mqtt` is Synced and Healthy. Those two show an error until the merge, since their folders are
not in gitops-tenants yet. Create the claims that the
gitops-tenants manifests will adopt, under the same names, and fill each through a pod that runs as the apps' user,
so that every restored file belongs to it. A claim that already holds data is refused:

```sh
restore() (
  set -eu
  namespace="$1" claim="$2" size="$3" archive="$4" expected="$5"
  kubectl $talos apply --filename - <<YAML
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: $claim
  namespace: $namespace
spec:
  accessModes: [ReadWriteOnce]
  resources:
    requests:
      storage: $size
---
apiVersion: v1
kind: Pod
metadata:
  name: restore
  namespace: $namespace
spec:
  securityContext:
    runAsNonRoot: true
    runAsUser: 65532
    runAsGroup: 65532
    seccompProfile:
      type: RuntimeDefault
  containers:
    - name: restore
      image: docker.io/library/busybox:1.38.0@sha256:850f8d5ddea5167d5818f023fbbf809d9dcffc9d3c844e597e26b27b401ab7d5
      command: [sleep, "3600"]
      securityContext:
        allowPrivilegeEscalation: false
        readOnlyRootFilesystem: true
        capabilities:
          drop: [ALL]
      volumeMounts:
        - name: data
          mountPath: /data
  volumes:
    - name: data
      persistentVolumeClaim:
        claimName: $claim
YAML
  kubectl $talos --namespace "$namespace" wait --for condition=Ready pod/restore --timeout 300s
  kubectl $talos --namespace "$namespace" exec restore -- sh -c 'test -z "$(ls -A /data)"'
  kubectl $talos --namespace "$namespace" exec -i restore -- tar -C /data -xzof - < "$archive"
  kubectl $talos --namespace "$namespace" exec restore -- test -s "/data/$expected"
  kubectl $talos --namespace "$namespace" delete pod restore
  echo "restored $claim"
)

restore smart-home-home-assistant home-assistant-config 10Gi homeassistant-pvc-config.tgz .storage/core.config_entries
restore smart-home-zigbee2mqtt zigbee2mqtt-data 1Gi zigbee2mqtt-data.tgz configuration.yaml
kubectl $talos --namespace smart-home-zigbee2mqtt run check --rm -i --restart Never --quiet \
  --image docker.io/library/busybox:1.38.0@sha256:850f8d5ddea5167d5818f023fbbf809d9dcffc9d3c844e597e26b27b401ab7d5 \
  --overrides '{"spec":{"securityContext":{"runAsNonRoot":true,"runAsUser":65532,"seccompProfile":{"type":"RuntimeDefault"}},"containers":[{"name":"check","image":"docker.io/library/busybox:1.38.0@sha256:850f8d5ddea5167d5818f023fbbf809d9dcffc9d3c844e597e26b27b401ab7d5","command":["sh","-c","grep -E \"^[[:space:]]+(network_key|pan_id|ext_pan_id):\" /data/configuration.yaml | grep -vc GENERATE"],"securityContext":{"allowPrivilegeEscalation":false,"capabilities":{"drop":["ALL"]}},"volumeMounts":[{"name":"data","mountPath":"/data"}]}],"volumes":[{"name":"data","persistentVolumeClaim":{"claimName":"zigbee2mqtt-data"}}]}}'
```

If a restore fails, delete `pod/restore` and that claim, then run it again. Merge the gitops-tenants pull request only
if both restores printed `restored <claim>` and the last command
printed `3`. Zigbee2MQTT started on an empty volume would form a new Zigbee network on the
coordinator that k3s shares, which unpairs every device on both sides. Once the folders reach the branch that
Argo CD follows in gitops-tenants, it adopts both claims and starts the apps.

## 3. Point Home Assistant at the new broker

Home Assistant keeps its MQTT settings in `.storage`, so they still name the k3s broker. Read the credentials that
the platform made for it:

```sh
kubectl $talos --namespace smart-home-home-assistant get secret mqtt --output json \
  | jq -r '.data | map_values(@base64d) | del(."ca.crt")'
kubectl $talos --namespace smart-home-home-assistant get secret mqtt --output jsonpath='{.data.ca\.crt}' | base64 -d > mqtt-ca.crt
```

In Home Assistant, turn on Advanced mode in your user profile, then Settings → Devices & services → MQTT →
Reconfigure: broker `mosquitto.mosquitto.svc.cluster.local`, port 8883, that username and password, then Advanced
options → broker certificate validation: Custom, and upload `mqtt-ca.crt`. Delete `mqtt-ca.crt` afterwards.

## 4. Move the hostnames

The k3s tunnel still holds the public hostnames in the Cloudflare dashboard. Remove them there, and delete any DNS
record left for them, since the dashboard does not always delete it. Then add them to `tunnel_routes` of
`accounts/cloudflare` and apply, which creates their records on the new tunnel:

```hcl
"<host>" = { service = "http://home-assistant.smart-home-home-assistant.svc.cluster.local:8123" }
```

Until [#50](https://github.com/gsuquet/infra/issues/50) adds the client-certificate rule, route Home Assistant
only: the Zigbee2MQTT frontend has no token of its own.

## 5. Check

* Zigbee2MQTT's log shows the coordinator connected and `Connected to MQTT server`.
* A device toggles from Home Assistant, and its state comes back.
* Home Assistant shows the existing users and integrations, not the onboarding screen.

## Way back

Until the k3s SSD is reused, k3s can take over again with the data it had at the export:

1. On Talos, stop Argo CD and both apps, so that nothing starts on Talos's copy when it boots again. If Talos cannot
   be reached, run these first thing at its next boot:

    ```sh
    kubectl $talos --namespace argocd scale statefulset argocd-application-controller --replicas 0
    kubectl $talos --namespace smart-home-home-assistant scale deployment home-assistant --replicas 0
    kubectl $talos --namespace smart-home-zigbee2mqtt scale deployment zigbee2mqtt --replicas 0
    ```

2. Shut `olympus` down and boot it from the k3s SSD.
3. Start the apps:

    ```sh
    kubectl $k3s --namespace homeassistant scale deployment homeassistant zigbee2mqtt mosquitto --replicas 1
    ```

4. Start Argo CD again only if homelab `main` still holds the folders recorded at the export, which `cmp` checks:

    ```sh
    homelab_trees | cmp homelab-trees.txt - \
      && kubectl $k3s --namespace argocd scale statefulset argocd-application-controller --replicas 1 \
      && kubectl $k3s --namespace argocd scale deployment argocd-applicationset-controller --replicas 1
    ```

    If `cmp` reports a difference, revert those folders in homelab first, or leave Argo CD stopped.

5. Add the hostnames back to the k3s tunnel in the dashboard, after removing them from `tunnel_routes`.

What changed in Home Assistant on Talos, such as history and edited automations, stays on Talos.

## Move again after a way back

Talos's copy is older than k3s's, so replace it rather than starting from it. Export from k3s as in step 1, boot
Talos, and check that Argo CD and both apps are still stopped as in step 1 of the way back. Then delete the old
claims, which deletes their volumes, restore as in step 2, and start Argo CD again, which starts the apps:

```sh
kubectl $talos --namespace smart-home-home-assistant delete pvc home-assistant-config
kubectl $talos --namespace smart-home-zigbee2mqtt delete pvc zigbee2mqtt-data
kubectl $talos --namespace argocd scale statefulset argocd-application-controller --replicas 1
```

Run the restore between the deletes and the last command. Then redo steps 3 and 4, since the new export points Home
Assistant at the k3s broker again and the way back gave the hostnames to the k3s tunnel, and check as in step 5.
