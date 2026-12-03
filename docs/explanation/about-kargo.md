# About Kargo

The `kargo` component renders Kargo resources from the same promotion pipelines that `mise run promote` reads, so
that promotions can run without a person at the keyboard. No cluster runs it yet: its steps and its hardening are
tested offline only, and [#126](https://github.com/gsuquet/infra/issues/126) installs it on a local cluster, after the
host prerequisites of [#93](https://github.com/gsuquet/infra/issues/93).

## How it works

`kargo` installs the Kargo chart without the admin account and without the Argo CD and Argo Rollouts integrations;
Dex stays off and the external webhook server on, as the chart defaults. It is enabled only on the cluster that
hosts Kargo, which must also enable `cert-manager`: `kargo` lists it in `requires`, so `schemas:check` refuses a
cluster without it, a `kargo` target that cert-manager does not support, and a `kargo` `syncWave` not later than
cert-manager's: `kargo` takes wave 3 and cert-manager wave 2, so cert-manager is Healthy before Kargo syncs. For each
component enabled on a cluster, it takes the component's pipeline with only the stages whose cluster enables it, and
renders, in the Project `platform`:

* one **Warehouse** per component on infra `main`, polled every 24 hours and on the GitHub webhook, whose include
  paths are the render inputs: the component folder with its values layers, every `cluster.yaml` and
  `component.yaml`, `gitops/tenants`, `gitops/promotion`, `gitops/github-apps`, the render task with its library,
  the cluster schema that holds the default availability, and `.mise/mise.lock`, and whose exclude path is the
  component's `tests/`, which the render never reads;
* one **Stage** `<cluster>--<component>` per stage, fed by the Warehouse when it has no `after`, else by its upstream
  Stages with `availabilityStrategy: All` and `requiredSoakTime` from `soak`;
* a **ProjectConfig** that auto-promotes the stages with `promote: true`;
* the **ClusterPromotionTask** `promote-platform-component`, whose steps live in `sources/files/`;
* a **ClusterConfig** that declares the GitHub webhook receiver, with its Secret `github-webhook` in
  `kargo-system-resources`.

```mermaid
flowchart TD
    check["Wait while an upstream fails"] --> commit["Commit the source file"]
    commit -->|already holds it| done["End without a deployed wait"]
    commit -->|new commit| pr["Push branch, open PR"]
    pr -->|merge: auto| auto["Squash merge when mergeable"]
    pr -->|merge: manual| person["Wait for a person"]
    auto -->|fails or times out| person
    auto --> deployed{"Latest deployed status"}
    person --> deployed
    deployed -->|success| pass["Promotion succeeds"]
    deployed -->|failure or timeout| fail["Promotion fails"]
```

A Promotion fails rather than retries: every failure ends with a person promoting again.

The waits are bounded: an upstream that fails, one hour; an auto-merge, 2 hours; a manual merge, 7 days; the
deployed status on the merge commit, 15 minutes. The steps tolerate errors in total, not in a row: 3 for the clone,
the push and the pull request, 20 for the wait on a manual merge, and 5 for each `http` step.

The chart follows the platform rules of [About GitOps delivery](about-gitops-delivery.md#how-it-works): Pod Security
`restricted` on `kargo`, a non-root, read-only container without capabilities or privilege escalation, CPU and memory
requests, a memory limit and the `platform-critical` PriorityClass on every pod. With a CPU request and no CPU limit,
the chart sets `GOMAXPROCS` from `requests.cpu` rounded up, so every Kargo pod runs with 1: raising a pod's CPU request
above one core raises its parallelism. On a highly available cluster, the API server, the Kubernetes webhook server and
the external webhook server run 2 replicas, with a PodDisruptionBudget of `minAvailable: 1` and a topology spread of one
per node; `values-single-node.yaml` brings them back to one replica. The controller and the management controller run
one replica everywhere.

Kargo issues the certificates of its API server and of both webhook servers from its own `kargo-selfsigned-cert-issuer`,
a self-signed Issuer in `kargo` that the chart renders, and cainjector copies the webhook certificate into Kargo's
webhook configurations. Kargo never uses the `cluster-ca` ClusterIssuer.

On kind and Talos, the `kind` and `talos` values layers turn on Cilium network policies in `kargo`, like those of
`argocd` and `cert-manager`: `default-deny` allows the namespace's own pods, the node, the API server and kube-dns;
`allow-api-server-to-webhooks-server` lets the API server (`kube-apiserver` and `remote-node`) reach the Kubernetes
webhook server on its port named `webhooks-server` (9443); `allow-controller-egress` lets the controller reach the
names of `ciliumNetworkPolicies.controllerHosts` on 443:

* `github.com`, where the Warehouses poll infra and the promotion clones and pushes gitops-platform over HTTPS;
* `api.github.com`, where the promotion opens, merges and waits for the gitops-platform pull request, and its `http`
  steps read the deployed statuses.

The Warehouses subscribe to Git only, so the controller reaches no image or chart registry. No other Kargo pod reaches
outside the cluster: Dex and OIDC are off, and the API server, the webhook servers and the management controller only
talk to the API server. No Gateway route reaches `kargo`, so the API server and the external webhook server answer only
inside the namespace, and the GitHub webhook of the Warehouses cannot reach Kargo yet. `cluster:check` on a cluster that
enables `kargo` checks the denied and allowed paths, and that the API server still calls the webhook server.

The controller signs its commits as `Kargo <kargo@infra.gsuquet.com>`, with the ASCII-armored GPG key without a
passphrase in `data.signingKey` of the Secret `kargo-git-signing-key`, in the namespace `kargo`.

## Why it works this way

**One pipeline file, two runners.** `promote` and Kargo read the same stages, so a pipeline can move to Kargo one
stage at a time.

**One controller, one management controller.** The chart fixes both at one replica with the `Recreate` strategy, and
neither elects a leader: Kargo 1.12 starts their controller-runtime managers without leader election, so a second
controller would run each Promotion step twice, a push or a merge among them, and a second management controller would
reconcile each Project at the same time as the first. Both are in `singleReplicaWorkloads`, and Kargo's
[architecture](https://docs.kargo.io/operator-guide/architecture) runs "just a single controller instance" in its
simplest configuration. A drain or a crash pauses promotions until the pod is back; the webhook servers keep answering.

**A namespaced self-signed Issuer, not `cluster-ca`.** Kargo's certificates only need the trust that cainjector copies
into its webhook configurations, so the chart's own Issuer suffices. Leaving `cluster-ca` alone keeps Kargo out of the
approver policy of [#149](https://github.com/gsuquet/infra/issues/149): it has no cluster-wide CA to police for Kargo.

**The signing key never goes to GitHub.** The chart imports it into the controller keyring with ultimate trust, so
`github-push` replays the commits it signed through the GitHub API, and GitHub signs them. GitHub verifies such bot
commits only when Kargo's credential for gitops-platform is a GitHub App installation.

## How Kargo differs from promote

| Point | `mise run promote` | Kargo |
|---|---|---|
| Upstream with no status yet | blocks | does not block |
| Open-stay check | every commit of the stay | the first 100 statuses of the `main` head |
| Upstream holds the commit | its `source` file says so | Kargo's `currentlyIn` says so |
| Soak starts | at the first success, again after a failure | at the end of the upstream's Promotion, never again |
| Failed promotion | run `promote` again | the Freight stays until a person promotes it |
| Pipeline and upstream Apps read from | infra `origin/main` | the `kargo` component rendered on the host |
| Cluster enables the component | checked at the commit | not checked |
| Newer commits during a manual merge | promoted by the next run | held by the Stage for up to 7 days |
| GitHub API | authenticated `gh` | unauthenticated, 60 requests per hour per IP |

An unauthenticated poll that gets a 403 matches neither condition, so the step polls silently until its timeout.
[#93](https://github.com/gsuquet/infra/issues/93) tracks it, with the Secrets, the login, and the case where the
Promotion ends without a deployed wait.

## Related

* [About promotion](about-promotion.md): the gate of `mise run promote`.
* [About deployed statuses](about-deployed-statuses.md): the statuses both runners read.
* [Kargo documentation](https://docs.kargo.io/).
