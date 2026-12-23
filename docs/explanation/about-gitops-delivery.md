# About GitOps delivery

A change to the catalog of infra reaches a cluster only through gitops-platform: infra holds the source, and
gitops-platform holds what each cluster's Argo CD applies. Knowing the path explains why a merge to infra deploys
nothing, and why the bootstrap is the only time infra writes to a cluster.

## How it works

```mermaid
sequenceDiagram
    participant Op as Operator
    participant Infra as infra
    participant Platform as gitops-platform
    participant Argo as Argo CD
    Op->>Infra: merge a catalog change
    Op->>Platform: mise run promote opens a PR
    Platform->>Platform: bot renders the source commit
    Op->>Platform: squash merge once provenance passes
    Argo->>Platform: sync clusters/<cluster>/<component>/
    Argo->>Platform: post deployed status
```

A merge to infra changes no cluster until a promotion moves a `source` file in gitops-platform.

**Catalog.** A component is a Helm chart in `components/<component>/sources/`, with its default values in
`sources/values.yaml` and its namespace and `syncWave` in `component.yaml`. A component that needs another one on its
cluster names it in `requires`, as `kargo` names `cert-manager`: `schemas:check` refuses a cluster that enables it
without each required component, a required component that does not support every target of the component, and one
whose `syncWave` is not earlier than the component's, which also refuses a cycle of `requires`. The rule holds for a
baseline required component too: `baseline` means every cluster of its targets enables it, not that
`cluster:bootstrap` applies it before the waves. No component can require `argo-cd-apps`: it renders every
Application and syncs after all of them. A cluster enables components in `clusters/<cluster>/cluster.yaml` and
overrides their values there. `manifests:render` sets
`gitops.cluster` (with `githubApp`, the name and IDs of the cluster's GitHub App from `github-apps/<app>.yaml`),
`gitops.tenants` and `gitops.pipelines` (each stage with the App of its cluster) last, so a cluster file cannot change
them. It fails when two components of a cluster render the same Namespace, or when a stage with `merge: auto` waits for
an upstream whose App another cluster names. GKE gets neither `gateway-api` nor `cilium`: it owns its Gateway API CRDs
and runs Dataplane V2. Only Talos gets `local-path-provisioner`, as kind ships its own `local-path` StorageClass: it is
the default StorageClass and provisions under `/var/mnt/local-path-provisioner`, where Talos mounts the user volume
named `local-path-provisioner`.

**Cilium.** On kind and Talos, Cilium encrypts the traffic between pods of different nodes with WireGuard, and leaves
node-to-node encryption off, since Cilium deprecates it in 1.21 and removes it in 1.22 (see the 1.21 Deprecated Options
in the [upgrade notes](https://docs.cilium.io/en/latest/operations/upgrade/)). The encryption is enforced: strict
ingress mode (`encryption.strictMode.ingress.enabled`) is on whatever the availability, so each node drops the pod
traffic of another node that did not arrive through WireGuard, on the node network or in plain VXLAN alike, on the
interfaces Cilium manages: a Talos node with another pod-routable interface sets Cilium's `devices`
([Transparent Encryption](https://docs.cilium.io/en/v1.20/security/network/encryption/)). It covers pod-to-pod traffic
only: traffic from a node or its host-network pods, such as the API server's calls to a webhook, which arrive as
`remote-node`, still crosses unencrypted, and strict mode lets it in. Strict mode needs WireGuard already running on
every node: in the same agent rollout as WireGuard, an agent that has restarted drops the pod traffic of the nodes that
have not. Gateways, and every other LoadBalancer Service, get an address from
the LB IPAM pool that `loadBalancerIPPool.blocks` of the `cilium` values of the cluster file sets, and a node
announces it over L2 (ARP). The render requires the pool on kind; a cluster without it, such as a Talos cluster reached
only through Cloudflare Tunnel, renders neither the pool nor the L2 announcement policy. On kind, the pool lies in the subnet of the `kind` Docker network,
above the addresses Docker gives the nodes. `cluster:up` owns that network: it creates it IPv4-only on the subnet that
[`.mise/tasks/_lib/kind-network.sh`](../../.mise/tasks/_lib/kind-network.sh) declares, 172.18.0.0/16, and refuses a
network on another subnet, while `schemas:check` and `cluster:up` refuse a pool outside it. Each kind cluster has its own
block, though they never run together. `cluster:check` creates a Gateway, checks that its address comes from the pool
and that it answers from the node network, and checks that pod traffic between two nodes goes through `cilium_wg0`. On
kind, it also sends datagrams to a pod from a container on the node network, with the address of a pod of another node,
once routed to the node and once in VXLAN with that pod's identity, and checks that the node drops them as `Traffic is
unencrypted` while the same pod's datagrams through WireGuard arrive. On Talos, which has no such host, the check
only reads that every agent runs strict ingress mode.

**High availability.** On a highly available cluster, every platform controller runs 2 replicas, with a
PodDisruptionBudget of `minAvailable: 1` and a topology spread of one per node that sets `nodeTaintsPolicy: Honor`, so a
tainted control plane is not counted as an empty node, and `matchLabelKeys: [pod-template-hash]`, so a rollout counts
only the pods of the new revision. The exception is a controller that shards its work by cluster, such as Argo CD's
application controller: a second replica would idle. A component names each workload that runs one replica, with its
reason, in `singleReplicaWorkloads` of its `component.yaml`, and the replica check of `cluster:check` skips it. A drain
leaves both replicas of each spread pair on the remaining worker: once the node is back, `kubectl -n <namespace> rollout
restart deployment` spreads them again. Whatever the availability, every platform pod has CPU and memory requests, a
memory limit and no CPU limit, and the platform controllers use the `platform-critical` PriorityClass in namespaces that
enforce Pod Security `restricted`. Cilium is the exception: it runs in `kube-system`, the only `privileged` namespace,
keeps `system-node-critical` for its agents and `system-cluster-critical` for its operator, and spreads its operator
replicas by the chart's pod anti-affinity instead of a topology spread. VolSync's chart takes no topology spread
either, so its two replicas use a required pod anti-affinity: after a drain, the second one stays Pending until a
node is free of the first. Kargo's controller and management controller run
one replica: see [About Kargo](about-kargo.md#why-it-works-this-way).

**Argo CD.** Argo CD stays private, never behind a Gateway route. Its defaults disable the `admin` account and set
`policy.default: role:readonly`: with no SSO and no local account, no one logs in to the UI or the API, and
`role:readonly` is the floor every authenticated account gets: an account added later reads everything, and gets more
only through `policy.csv`. Operators use `argocd --core` or `argocd admin dashboard`, which skip Argo CD's RBAC and act
with the caller's Kubernetes permissions. A cluster that needs the `admin` account, such as `kind-loc-01`, sets
`configs.cm.admin.enabled: true` under the `argo-cd` values of its cluster file; that account then holds `role:admin`
through Argo CD's built-in policy, reached with `kubectl port-forward`. The repo-server and the server follow the high
availability rule. The application controller runs one replica everywhere: Argo CD gives each managed cluster to a
single controller shard and never moves it to another replica, so with one cluster a second controller would stay idle.
A drain or a crash of the controller pauses reconciliation until its StatefulSet pod is back, while the servers keep
serving. Redis runs one replica everywhere: it is a cache, and its highly available mode needs 3 nodes with one replica
on each. The notifications controller runs one replica too, since each replica would post every deployed status.
`argo-cd` renders the `platform-critical` PriorityClass on every cluster, for Argo CD, cert-manager, External Secrets, VolSync and Kargo. The class
lives in `argo-cd` because it is the only baseline component on every target that `cluster:bootstrap` applies, so it
exists before Argo CD syncs cert-manager, External Secrets or Kargo; `Prune=false,Delete=false` keeps it if the `argo-cd` Application is
deleted. The `argocd-redis-secret-init` Job runs without it: Argo CD runs it as a PreSync hook, before the sync that
would create the PriorityClass on a cluster that lacks it. Promote `argo-cd` to a cluster before any component that uses
`platform-critical`: otherwise that component's new pods are refused admission and its Application goes Progressing,
then Degraded, until `argo-cd` arrives.

**cert-manager.** The controller, the webhook and the cainjector follow the high availability rule; the chart passes
each spread through unchanged, so `values.yaml` gives each one a `labelSelector` on its `app.kubernetes.io/component`.
The controller and the cainjector elect a leader: the second replica stands by and takes over when the leader goes,
instead of sharing the work. The webhook has no leader: both replicas answer the API server, which calls it on every
cert-manager resource. The High Availability section of cert-manager's [best
practice](https://cert-manager.io/docs/installation/best-practice/) advises 3 webhooks; 2 keep it answering through a
drain, as the rule asks of every platform controller. On every cluster, the `self-signed` Issuer signs the `cluster-ca`
Certificate, a one-year CA that keeps its private key and is renewed 90 days before it expires, and the `cluster-ca`
ClusterIssuer issues from it. The renewed CA has the same subject and key: certificates issued before it still verify,
and a copy of the old CA certificate (a leaf's `ca.crt`, or a caBundle that cainjector copied from it) still verifies
new ones until it expires, for leaves renewed at least every 90 days. Changing the CA key needs a trust bundle with both
CAs. Sync waves keep the order: the Deployments first, the Issuer and the CA Certificate once the webhook answers, the
ClusterIssuer once the Certificate is Ready. cert-manager's roles do not aggregate into `view`, `edit` and `admin`:
whoever may create a Certificate gets any name, or a CA, from `cluster-ca` until
[#149](https://github.com/gsuquet/infra/issues/149). `cluster:check` gets a certificate from `cluster-ca` in a throwaway
namespace and verifies it against the CA with `openssl`. Let's Encrypt issuers wait for External Secrets
([#45](https://github.com/gsuquet/infra/issues/45)).

**External Secrets.** The `external-secrets` component installs the External Secrets Operator with every CRD of its
chart, the generators such as `Password` among them, and builds no store: the `secrets` stores come with
[#184](https://github.com/gsuquet/infra/issues/184). The controller, the webhook and the cert-controller follow the high
availability rule; the controller and the cert-controller elect a leader, and both webhook replicas answer the API
server. The cert-controller writes the webhook's certificate and injects its CA into the
`ValidatingWebhookConfigurations`, a field the render leaves out, as cainjector does for cert-manager, so Argo CD's
server-side apply leaves it alone. Its
roles do not aggregate into `view`, `edit` and `admin`, as cert-manager's. An `ExternalSecret` that feeds a password to
two sides, such as a broker and its clients, sets `refreshPolicy: CreatedOnce` and `target.immutable: true`: the default
`Periodic` policy asks a `Password` generator for a new value at every `refreshInterval`, `CreatedOnce` alone still
generates a new one when the `ExternalSecret` is recreated, and only an immutable target keeps the existing value then
(see [Update behavior with 3 different refresh
policies](https://github.com/external-secrets/external-secrets/blob/v2.15.0/docs/api/externalsecret.md)). `cluster:check`
generates a password through such an `ExternalSecret` within a minute, restarts the controller, and checks that the
password has not changed once the restarted controller serves a second `ExternalSecret`.

**VolSync.** The `volsync` component runs the backups that a `ReplicationSource` declares and the restores that a
`ReplicationDestination` declares, each as a Job in the namespace of its volume, and holds no backup target itself: the
restic repository, its password and the S3 credentials come from a Secret of that namespace. It is not a baseline
component, and supports kind and Talos only. A source and a destination set `copyMethod: Direct`, since
`local-path-provisioner` has no CSI snapshots: a backup reads the live volume, so its copy is crash-consistent. Their
`moverSecurityContext` must satisfy Pod Security `restricted`. The controller watches `VolumeSnapshots` whatever the copy
method, and stops after two minutes when their CRD is missing, so the chart also holds that CRD, vendored from
[external-snapshotter](https://github.com/kubernetes-csi/external-snapshotter) by `mise run vendor:volume-snapshot-crd`,
without a snapshot controller. A cluster that gets a CSI driver with snapshots, or GKE, which manages that CRD, needs it
out of this chart first. The bucket must exist before the first backup: with none, restic retries for a minute before it
creates it. `cluster:check` backs up a file from a volume to a throwaway S3 server
([Versity S3 Gateway](https://github.com/versity/versitygw), as MinIO no longer publishes images), with a password from an
External Secrets generator, and reads it back from a new volume.

**Network policies.** On kind and Talos, `argocd`, `cert-manager`, `external-secrets` and `volsync` deny the traffic their
components do not need, with Cilium network policies that the `kind` and `talos` values layers of `argo-cd`,
`cert-manager`, `external-secrets` and `volsync` turn on
(`ciliumNetworkPolicies.enabled`); GKE renders none until it gets its own policies with its first cluster. In each
namespace, the `default-deny` policy selects every pod, so Cilium drops whatever no policy allows, and allows only:
ingress from the namespace's own pods and from `host`, the pod's own node and its host-network pods, the kubelet
and its probes among them; egress to the namespace's own
pods, to the API server, and to kube-dns through Cilium's DNS proxy, which records the addresses that names resolve
to. The other policies add what one workload needs and leave the default-deny decision to `default-deny`
(`enableDefaultDeny: false`): the API server reaches `argocd-server` (for the `services/proxy` of `cluster:check`) and the
cert-manager webhook, each on its container port named in the policy (`server`, `https`); the repo-server reaches the names of `ciliumNetworkPolicies.repoServerHosts` and the notifications
controller those of `ciliumNetworkPolicies.notificationsHosts`, on 443 only, `github.com` and `api.github.com` by
default. A cluster that syncs from another Git host adds it there in its cluster file. The API server's calls to a pod of
another node arrive from the Cilium host address of the control plane, which Cilium labels `remote-node`: on kind,
`kube-apiserver` alone never matched them. Both policies of the API server therefore also allow `remote-node`, which
opens their one port to every other node and its host-network pods. On kind and Talos, the `argo-cd` layer
also turns off the chart's own NetworkPolicies: Cilium enforces them too and adds their allows to its own, and the
chart's allow every ingress to `argocd-server` and to the metrics ports. Allows add up and a deny always wins, so a
later policy that denies, such as the tenant isolation of [#82](https://github.com/gsuquet/infra/issues/82), must not
select these namespaces. `external-secrets` allows less: its pods talk to no one but the API server, so its
`default-deny` allows ingress from `host` and egress to the API server only, without kube-dns or the namespace's own
pods, and the API server, from `kube-apiserver` or `remote-node`, reaches the webhook on its port named `webhook`. A
store that names its server by DNS, such as the Kubernetes provider's default `kubernetes.default`, needs kube-dns added
to it. `volsync` allows ingress from `host` and egress to the API server only: the Jobs that reach S3 run in
the namespaces of the volumes. `kube-system`, where Cilium and the Gateway API run, gets no policy. `kargo` follows the same
model: the API server reaches its Kubernetes webhook server on the port named `webhooks-server`, and only its controller
reaches the names of `ciliumNetworkPolicies.controllerHosts` (see [About Kargo](about-kargo.md#how-it-works)).
`cluster:check` runs a probe pod outside and inside each namespace, and checks that the outside pod cannot reach its
services, that the inside pod reaches the API server and its neighbours but no other host, that each workload with
allowed names reaches them and not the names of the other workload or another host, and that the API server still calls
the cert-manager webhook. In `external-secrets`, the inside pod reaches the API server by its address and neither
kube-dns nor the address of another host, and the API server still calls the External Secrets webhook.

**Values layers.** A component's defaults are its highly available configuration. A cluster relaxes them only
through two optional layers of the component, merged in this order:

```text
sources/values.yaml                   defaults, the highly available configuration
sources/values-<target>.yaml          platform specifics of kind, talos or gke
sources/values-<availability>.yaml    capacity of single-node: replicas, disruption budgets, topology spread, sizes
cluster.yaml values                   settings of one cluster
gitops.*                              set by manifests:render
```

`availability` in `cluster.yaml` is `single-node` or `highly-available`, and `highly-available` when omitted, so a
cluster that forgets it gets no relaxation: on a single node, some of its pods may stay Pending, such as replicas with a
required anti-affinity, and `cluster:check` reports them. Availability is capacity, not an environment: a production
cluster may run on one node. The single-node layer relaxes capacity only and keeps every security setting, which never
depends on availability; a cluster that needs a different security setting sets it in its own `cluster.yaml`. Capacity
in a target layer would also shrink a highly available cluster of that target, such as a multi-node kind cluster, so the
target layer holds platform specifics only and the availability layer capacity only. `schemas:check` rejects a
`values-highly-available.yaml`, since the defaults are the highly available configuration, any other `values-*` file
that is not `values-<target or availability>.yaml`, since no render would read it, and a cluster file that still sets
the former `profile`. Helm replaces a list whole and deletes a key set to `null`, so a later layer that extends a list
repeats it. The render passes `values.yaml` as a values file too: Helm honours a `null` of the chart's own defaults
under a subchart key only when a values file sets that key, so without it the same default would remove a subchart
setting on one cluster and keep it on another. Templates read the availability as `gitops.cluster.availability`.

`manifests:test` generates one cluster for each target and availability of the cluster schema, named `<target>-single`
or `<target>-ha` (`kind-single`, `talos-ha`) to fit the cluster name limit, enabling every component that lists the
target, then renders it, validates it with kubeconform and compares it with
`tests/manifests/every-target-and-availability/expected/`, so a layer is tested before any cluster uses it. A new
availability needs its short name in `manifests:test`, which fails without one. The comparison leaves out the files of
each component's `charts/` and `crds/`, which change with every upstream release; kubeconform still validates them. It
compares instead the values of each parent chart after every layer, without the defaults of its subcharts, in
`expected/values/clusters/<cluster>/<component>.yaml`, so a change to a target or availability layer shows in the
clusters it reaches; a `key: null` under a subchart key removes that subchart default and shows as `null`.
`expected/hardening/<cluster>.txt` digests the full render: for each Deployment, StatefulSet, DaemonSet, Job and
CronJob, its replicas, the priority class, host namespaces, service account token, volume types, topology spread and
security context of its pods, and the requests, limits, host ports and security context of each container; then the
HorizontalPodAutoscalers, the PodDisruptionBudgets and the Pod Security labels. A chart bump that changes one of them
fails `manifests:test` until `--update`. Each cluster's Kargo render is compared without the Stages of the other
clusters, which are the same in all of them. `cluster-values.yaml` beside `expected/` holds the values to set on every
generated cluster, and `cluster-values/<cluster>.yaml` those of one generated cluster, merged over them: the Gateway
address pool of `cilium`, from the documentation range 192.0.2.0/28, on every generated cluster but `talos-single`,
which renders a cluster without a pool. `tenants/` holds the
tenant every generated cluster onboards, and `github-apps/` the default GitHub App whose fixture IDs each generated
cluster renders.

**Render.** `manifests:render` writes one folder per component, one file per resource, and a `source` file that
names the infra commit. The render moves every CRD to wave -1 and marks it `Prune=false,Delete=false`.

**Rendered diff.** On each pull request that changes GitOps files, the `manifests-diff` job runs `manifests:diff`
between the merge commit and its base, and posts the result as a comment. Each side renders its own GitOps tree,
the repository root or, for an older side that still has it, its `gitops/` folder, with its own
`.mise/tasks/` and `schemas/`: the base side runs the tasks of the pull request's base branch, `main` for most pull
requests, and the head side those of the pull request. Both use the tools pinned by the checkout that runs the diff,
the merge commit in CI. The comment heading names the base commit and the pull request head
it was rendered from, so a comment older than the last push names an older head. The diff and the job fail when
either side fails to render, with the render error in the job log; the comment then says that the render failed at
that head, with a link to the run. When another step of the job fails, the comment keeps the diff of an older head,
which its heading names.

**Sync waves.** `argo-cd-apps` renders one Application per component, in the wave of its `syncWave` (default 1):
`cilium`, `cert-manager`, `external-secrets`, `volsync` and `tenants` start once the wave-1 Applications are Healthy, and `kargo` after them. The
tenant Applications and the root Application take the wave after the highest component wave.

**Bootstrap.** Terraform creates only the cluster. `cluster:bootstrap` then reads the cluster's folders from
gitops-platform `main` and applies, once and server-side as Argo CD's field manager, the Gateway API CRDs, Cilium, and
Argo CD once CoreDNS is ready, each with its Namespaces, PriorityClasses and CRDs first, then the AppProjects and the
root Application. It leaves to Argo CD the resources annotated `SkipDryRunOnMissingResource=true`, whose CRD a
controller of the same render installs once it runs, such as the Cilium LB IPAM pool and L2 announcement policy;
`manifests:validate` skips them too, since no render holds their CRD. It also creates `argocd-notifications-secret`
from `~/.config/infra/github-apps/<app>.pem`, outside Argo CD, where `<app>` is the `infra.gsuquet.com/github-app`
annotation of the `argocd-notifications-cm` it applies, so the key always matches the IDs that ConfigMap holds. Argo
CD adopts the rest from gitops-platform and installs every other component. For a kind cluster, `cluster:up` passes
`--allow-unmerged`, which renders this checkout instead of reading `main`.

## Why it works this way

**Rendered manifests.** Storing the render in gitops-platform makes the reviewed diff the exact set of objects
applied, and lets a cluster pin each component to its own infra commit. infra stores no rendered output, so it
never drifts from its own source; the `provenance` check of gitops-platform proves that each folder is the render
of its `source` commit.

**Each side renders with its own tasks.** Rendering the base with the head's tasks would show a base that never
existed: a pull request that changes only `manifests:render` would show no diff, and one that changes the cluster file
format would fail on a base written in the old format. The base's tasks are those of the tip of the base branch, the
first parent of the merge commit. For most pull requests that is `main`, merged after review, which the pull request
cannot change. A stacked pull request targets another pull request's branch, whose tasks nobody has reviewed yet.
Either way, the job already runs the merge commit's own workflow and tasks, which contain that tip, and the base's tasks
run in the same step with the same permissions, so they gain nothing the pull request's code lacks. Locally, `--base`
and `--head` run the code of the revisions given: pass only revisions you trust. Both sides share one set of tools, so
a tool bump alone shows no diff here; `manifests:test` fails instead when the bump changes the render of its fixtures.

**Bootstrap as Argo CD's field manager.** Argo CD adopts the bootstrapped objects without a diff, and a field later
removed from Git leaves the cluster too. Helm hooks, such as the `argocd-redis` secret Job, run once as plain
objects at bootstrap, then as PreSync hooks under Argo CD.

**CRDs are never deleted.** Deleting a CRD deletes every custom resource of its kind, so deleting an Application
must not take its CRDs with it. The cost: a CRD removed upstream stays on the cluster and keeps its Application
OutOfSync until someone deletes it by hand.

**The root takes the last wave.** The root Application mirrors the health of its children. In an earlier wave, its
own health would gate the waves after it.

**The notifications Secret stays outside Argo CD.** The private key is never written to Git, and Argo CD never prunes
an object it does not own.

## Related

* [About deployed statuses](about-deployed-statuses.md): what Argo CD reports after a sync.
* [About promotion](about-promotion.md): which commit a `source` file may hold.
* [gitops-platform README](https://github.com/gsuquet/gitops-platform#run-gitops-platform): the render workflow and
  the `provenance` check.
