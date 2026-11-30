# infra

Terraform and GitOps for the platform: Kubernetes clusters on developer machines (kind), Raspberry Pis and local
servers (Talos) and Google Cloud (GKE), plus the Cloudflare account that fronts them.

`infra` is the greenfield successor of `gsuquet/homelab`, which stays frozen and keeps running the production
k3s cluster until a Talos cluster from this repository replaces it.

## Platform

* **Clusters**: kind, Talos (`siderolabs/talos` provider, no Ansible) and GKE, each created by Terraform.
* **Bootstrap**: Terraform creates only the cluster. `mise run cluster:bootstrap` then reads the cluster from
  gitops-platform `main` (kind: a local render) and applies its Gateway API CRDs, Cilium and, once CoreDNS is
  ready, Argo CD once, server-side as Argo CD's field manager (so a field later removed from Git leaves the
  cluster too), with the root Application of `argo-cd-apps`. Argo CD adopts them from gitops-platform and
  installs everything else. Helm hooks, such as the argocd-redis secret Job, run once there as plain objects, then
  as PreSync hooks in Argo CD. When `~/.config/infra/clusters/<cluster>/github-app.pem` exists, it also creates
  `argocd-notifications-secret` from it, outside Argo CD, which never prunes it; without the key, Argo CD syncs
  but posts no commit status.
* **Deployed statuses**: Argo CD notifications post the commit status `deployed/<cluster>/<component>` for each
  Application of the `platform` project, once Argo CD has reconciled it after its last operation finished, so a
  status can come up to one reconcile late. A status lands either on the revision of the last sync
  (`syncResult.revision`) or on a later commit no sync ran on (`sync.revision`), never on both. Argo CD runs no
  sync when a commit leaves the rendered manifests unchanged, such as a promotion that changes only `source`. A
  change that touches only a hook runs no sync either, so the hook does not run and the status still posts; the
  only hook rendered today, argo-helm's `redis-secret-init`, is harmless to skip. A commit that leaves a Synced
  component unchanged gets a status only if it is `main` HEAD at a reconcile, one per health change; commits that
  land between two reconciles get none, which the promotion gate does not need.
  * On `syncResult.revision`: `success` when the sync Succeeded and the Application is Healthy, unless it is
    Synced at a later revision, once per sync and health change; `failure` when the sync Succeeded and it is
    Degraded, unless `sync.revision` is a later commit, once per revision and health change; `failure` when the
    sync Failed or Errored, once per sync.
  * On `sync.revision`, a commit no sync ran on, when there was no sync yet or the last one Succeeded: `success`
    when the Application is Synced and Healthy; `failure` when it is Degraded, whatever its sync status, so the
    failure lands in the open stay; once per revision and health change. An Application Degraded at a
    `sync.revision` that is not a commit, such as `main` while its sync status is Unknown, still posts its failure
    on `syncResult.revision` when its last sync Succeeded and it was reconciled since; with no sync yet it posts
    nothing ([#94](https://github.com/gsuquet/infra/issues/94) tracks the gate-side fail-closed rule).

  Progressing, Missing, Unknown and Suspended post nothing. The root Application, labelled
  `infra.gsuquet.com/root-application: "true"` by argo-cd-apps, posts nothing: the default subscription selects
  `infra.gsuquet.com/root-application!=true`, since the root mirrors its children's health on a long-lived
  revision. GitHub refuses more than 1000 statuses per commit and context. A send that fails, a refused one
  included, is never retried under the same key: a success or a failed-sync failure is posted again at the next
  sync or health change, a Degraded failure at the next health change or revision. A perpetual self-heal drift
  loop posts one success per self-heal sync: with the v3.6.3 backoff (2s, factor 3, capped at 300s), about 288 a
  day, which reaches the cap on that commit and context in about 3.5 days. A health flap on a long-lived revision posts one status per health
  change on it, toward the same cap. The engine keeps the last 100 notified keys per Application, so after many
  no-op commits the success of an old `syncResult.revision` can be posted on it again; the promotion gate gains
  nothing from it. Each cluster signs in as its own GitHub App `gsuquet-cluster-<cluster>`, installed only on
  gitops-platform with `commit statuses: write` and the mandatory `metadata: read`; its numeric App ID and
  installation ID go in `githubApp` of the cluster's argo-cd values.
* **GitOps**: one vanilla, self-managed Argo CD per cluster, applying rendered manifests with sync waves. `infra`
  stores no rendered output. The render puts every CRD in wave -1 and marks it `Prune=false,Delete=false`: Argo
  CD never deletes a CRD, so the custom resources of its kind survive an Application deletion. A CRD removed
  upstream is left behind and keeps its Application OutOfSync; delete it by hand once no custom resource of its
  kind remains. A component's `syncWave` (default 1) orders its Application: cilium, cert-manager and tenants
  (wave 2) start after the wave-1 Applications are Healthy. Tenant Applications and the root Application take the
  wave after the highest component wave: tenants sync after the platform, and the root's own health never gates
  the sync of a later wave.
* **Catalog**: components in `gitops/components/`, enabled per cluster in `cluster.yaml`. A component's default
  values live in `sources/values.yaml`; `cluster.yaml` overrides them, and `manifests:render` sets
  `gitops.cluster`, `gitops.tenants` and `gitops.pipelines` last. Baseline:
  `gateway-api` (not GKE, which owns its CRDs), `cilium` (not GKE), `argo-cd`, `argo-cd-apps`, `cert-manager`,
  `tenants`. `kargo` is enabled only on the cluster that hosts Kargo, beside `cert-manager`. `manifests:render`
  fails when two components of a cluster render the same Namespace.
* **Kargo**: the `kargo` component installs the Kargo chart without the admin account and without the Argo CD and
  Argo Rollouts integrations (Dex stays off and the external webhook server on, as the chart defaults), and
  generates the promotion resources from `gitops.pipelines`: for each component enabled on a cluster, its pipeline
  (`gitops/promotion/<component>.yaml`, else `default.yaml`) with only the stages whose cluster enables it. In the
  Project `platform`:
  * one Warehouse per component on infra `main`, every 24 hours and on the GitHub webhook, whose include paths are
    the render inputs: the component folder, `glob:gitops/clusters/*/cluster.yaml`,
    `glob:gitops/components/*/component.yaml` (argo-cd-apps reads every component's namespace and wave),
    `gitops/tenants`, `gitops/promotion`, the render task with its library and `.mise/mise.lock`;
  * one Stage `<cluster>--<component>` per stage, which takes Freight from the Warehouse when it has no `after`, or
    else from the upstream Stages with `availabilityStrategy: All` and `requiredSoakTime` from `soak`;
  * a ProjectConfig that enables auto-promotion for the stages with `promote: true`;
  * the ClusterPromotionTask `promote-platform-component`, whose steps come from `sources/files/`: it clones
    gitops-platform, writes `clusters/<cluster>/<component>/source` and commits it. Only when that commit is new
    (`git-commit` is skipped when the file already holds the commit, and the Promotion then ends without waiting), it
    pushes `promote/<cluster>/<component>/<sha>` through the GitHub API and opens the pull request. With
    `merge: auto`, it merges it with squash once mergeable, trying every minute for at most 2 hours; when that merge
    fails or times out, the Promotion falls back to waiting for a person to merge, as with `manual` (checking every 2
    minutes for at most 7 days). It then waits for the latest `deployed/<cluster>/<component>` status by
    `gsuquet-cluster-<cluster>[bot]` on the merge commit, polling every 2 minutes for at most 15 minutes: `success`
    passes and `failure` fails the Promotion. When another commit supersedes the merge commit on `main` before Argo
    CD reports on it, the wait times out and a person re-promotes. The steps tolerate errors in total, not in a row:
    3 for the clone, the push and the pull request, 20 for the wait on a manual merge, 5 for each `http` step. The
    Stage passes `merge` as a variable that the condition of the merge step reads.
  * Before the task, each Stage checks every upstream that still holds the Freight: an `http` step waits, for at
    most an hour, while the latest `deployed/<upstream>/<component>` status by that upstream's App on
    gitops-platform `main` is `failure`, and while 100 statuses fill the page without one by that App. If the wait
    times out, the Promotion errors, Kargo does not retry it, and a person re-promotes.

  The controller signs its commits as `Kargo <kargo@infra.gsuquet.com>` with the GPG key of the Secret
  `kargo-git-signing-key` in the namespace `kargo`, whose `data.signingKey` holds an ASCII-armored GPG private key
  without a passphrase and with that UID. The key never goes to GitHub: the chart imports it into the controller
  keyring with ultimate trust, so `github-push` replays the commits it signed through the GitHub API with no custom
  author or committer, and GitHub signs them. GitHub verifies such bot commits only when the gitops-platform repository
  credential of Kargo is a GitHub App installation. Kargo does not verify untrusted commits. A ClusterConfig declares the cluster-wide
  GitHub webhook receiver, with its Secret `github-webhook` in `kargo-system-resources`. Kargo differs from `mise run
  promote` on these points:
  * an upstream without any status yet on `main` does not block;
  * the open-stay check reads only the statuses of the `main` head, not those of every commit of the stay, and only
    the first 100 of them;
  * an upstream still holds the Freight when Kargo says so (`currentlyIn`), not when its `source` file does;
  * the soak counts from the end of the upstream's Promotion, which waits for the first success, and never restarts
    after a failure (the open-stay check blocks while the upstream fails, without restarting the clock);
  * Kargo never retries a failed Promotion: the Freight stays until a person promotes it again;
  * the Stages come from the `kargo` component rendered on the host, not from infra `origin/main`, so a pipeline
    change applies only once `kargo` is promoted to the host;
  * nothing checks that the cluster enables the component at the Freight commit;
  * a Stage runs one Promotion at a time, so a `manual` stage holds newer Freight for up to 7 days;
  * the GitHub API is polled without authentication, 60 requests per hour per IP: a 403 matches neither expression,
    so the step polls silently until its timeout ([#93](https://github.com/gsuquet/infra/issues/93)).

  Before a host enables `kargo`, the prerequisites of
  [#93](https://github.com/gsuquet/infra/issues/93) (the Secrets, an authenticated GitHub API, a login) must be met.
* **Networking**: Cilium with kube-proxy replacement (GKE: Dataplane V2), Gateway API with one CRD owner,
  public exposure through Cloudflare Tunnel. A cluster-wide default-deny network policy is planned
  ([#82](https://github.com/gsuquet/infra/issues/82)) for the namespaces labelled
  `network.infra.gsuquet.com/policy: default-deny`; nothing enforces the label yet.
* **Tenants**: application code in its own repositories, rendered tenant manifests in
  [`gsuquet/gitops-tenants`](https://github.com/gsuquet/gitops-tenants), promoted by Kargo with git-only steps,
  onboarded from `gitops/tenants/`. A tenant is an OpenChoreo Namespace and declares `projects:`, each an
  OpenChoreo Project. A cluster lists the tenants it onboards in `cluster.yaml`. Per project, the `tenants`
  component renders the namespace `<tenant>-<project>`, labelled for the planned default-deny policy and enforcing
  Pod Security `restricted`, with a ResourceQuota and a LimitRange (defaults in its `sources/values.yaml`). A
  container whose request exceeds the LimitRange default limit (200m CPU, 256Mi memory, 2Gi ephemeral storage)
  must set an explicit limit, or the pod is rejected: a LimitRange does not check that the defaults it fills in
  are consistent with the request.
  `schemas:check` rejects a project namespace that starts with `kube-`, is `local-path-storage`, the name or
  namespace of a catalog component, or the namespace of another tenant's project. `argo-cd-apps` renders one
  AppProject per tenant, limited to gitops-tenants and the tenant's project namespaces, with no cluster-scoped
  resources and only the namespaced kinds written in its template, which no cluster value can change (workloads,
  Services, ConfigMaps, Secrets, ServiceAccounts, PersistentVolumeClaims, HorizontalPodAutoscalers,
  NetworkPolicies and HTTPRoutes), and
  one Application per project syncing the plain `*.yaml` manifests of `clusters/<cluster>/<tenant>/<project>/` from
  gitops-tenants `main` (Argo CD drops an empty `directory`, so the `include` pattern keeps the source a plain
  directory). Automated sync does not retry a failed sync on the same commit once its retries are spent: a manual
  sync, or a commit that changes its manifests (a no-op commit after a failed hook leaves it Synced and triggers
  nothing), is needed. To onboard the first tenant of a cluster, promote `tenants` first, so that its
  path exists when the root creates the `tenants` Application; inside the root sync, the waves create the
  namespaces before the tenant Applications. Removing a project or a tenant deletes its Application, which leaves
  the synced objects in place (`cascadeDelete` is false), and keeps its namespace, ResourceQuota and LimitRange
  (`Prune=false,Delete=false`): delete the namespace by hand. Until then, the `tenants` Application stays
  OutOfSync.
* **Secrets**: no secret store yet. External Secrets Operator with a store named `secrets` in every project
  namespace comes with [#45](https://github.com/gsuquet/infra/issues/45); the backend is still open.

## Layout

```text
landing-zone/cloudflare/   Cloudflare account: R2 state bucket, domains, Zero Trust
landing-zone/gcp/          GCP foundations for GKE (planned)
modules/                   every Terraform child module
clusters/<name>/           one Terraform root per cluster
gitops/components/<name>/  component catalog: component.yaml, sources/ (Helm chart and default values)
gitops/clusters/<name>/    cluster.yaml
gitops/promotion/          promotion pipelines: default.yaml and <component>.yaml
gitops/tenants/            one file per tenant
testdata/                  GitOps fixture, its expected render in testdata/expected/, invalid roots in
                           testdata/invalid-gitops/ that schemas:check or manifests:render must reject, and the
                           promotion fixture in testdata/promotion/
```

## Usage

Tools are pinned in `.mise/config.toml` with a lockfile:

```sh
mise install
pre-commit install --install-hooks
pre-commit install --hook-type commit-msg
```

The Cloudflare landing zone runs through `mise run tf` (write token) and `mise run tf:read` (read-only token);
credentials and the first-apply bootstrap are described in
[`landing-zone/cloudflare/README.md`](landing-zone/cloudflare/README.md).

`pre-commit run --all-files` runs the static checks with the tools mise pins. CI
([`ci.yml`](.github/workflows/ci.yml)) runs the same tools on every pull request and push to main, and skips the
checks whose files did not change. `terraform plan` stays local.

`mise run manifests:render` renders each cluster of `gitops/` to `rendered/clusters/<cluster>/<component>/`
(git-ignored), with a `source` file holding the infra commit, and `manifests:validate` checks that folder with
kubeconform. `--out`, `--cluster` and `--source` change the folder, the cluster and the GitOps tree;
`--component` (with `--cluster`) renders and replaces only `<out>/clusters/<cluster>/<component>/`. The source must
be a clean git checkout, since `source` names its commit; an extracted tree, such as `git archive` of a commit,
needs `--commit <sha>`. `manifests:test` renders `testdata/gitops` with the catalog's argo-cd-apps and tenants, and
the catalog's cert-manager and kargo on the host fixture `kind-host`, checks the CRD Prune/Delete override warnings,
validates the render without the Applications (the Kargo resources against the CRDs of the Kargo chart), then
compares it with `testdata/expected/`, without the files rendered from the upstream charts of cert-manager and kargo,
which Renovate bumps. It checks that setting `merge: manual` on `kind-host` in `testdata/gitops/promotion/hello.yaml`
changes only the `merge` variable of the Stage `kind-host--hello`, and that setting `tenantResourceWhitelist` in a
cluster file leaves the tenant AppProject unchanged. The runtime behaviour of the Kargo steps is tested only
offline; a Kargo end-to-end test is part of [#93](https://github.com/gsuquet/infra/issues/93). It also renders each root of `testdata/invalid-gitops/` that has an `expected-render-error`
file and fails unless the render fails with that message; `schemas:check` does the same with
`expected-schemas-check-error`. It also renders the argo-cd `argocd-notifications-cm` alone, checks that a client
ID, an App ID of 0, a missing App or installation ID, or `githubApp: null` fails, then runs `argocd admin
notifications trigger run` offline on each Application of `testdata/notifications/` and `template notify` on
each template, lists the templates each condition sends with their state and revision, and compares the
ConfigMap and the results with `testdata/expected-notifications/`. `trigger run`
evaluates `oncePer` but neither prints it nor deduplicates, so how often a status is posted is not tested. It does
not evaluate the subscription selector either, so the root exclusion is checked on the render instead: in every fixture cluster, only the root Application carries the label
the selector excludes. `--update` rewrites both expected folders.

The `gateway-api` component vendors the standard channel of the Gateway API release that mise pins as
`github:kubernetes-sigs/gateway-api`: `mise run vendor:gateway-api` replaces the chart's `crds/` and `templates/`,
which hold nothing else, with the split of its `standard-install.yaml`, and `--check`, which CI runs with
`vendor:test`, fails when any file there is missing, edited or added, or when the chart holds anything besides
`Chart.yaml` without dependencies, `crds/` and `templates/`.
Every Gateway API bump from Renovate fails CI until someone runs `mise run vendor:gateway-api` on its branch,
because the self-hosted Renovate runner allows no `postUpgradeCommands`.

`mise run promote <cluster> <component> [--to <commit>] [--dry-run]` opens a
[gitops-platform](https://github.com/gsuquet/gitops-platform) pull request that sets
`clusters/<cluster>/<component>/source` to an infra commit of `origin/main` (default: its tip), following the
promotion pipeline of the component on infra `origin/main`: `gitops/promotion/<component>.yaml`, or else
`gitops/promotion/default.yaml`. Each stage of a pipeline names a cluster, its upstream stages (`after`), a `soak`
duration, `promote` (whether a new commit starts a promotion, for Kargo) and `merge` (`auto` or `manual`, default
`manual`), in Kargo's vocabulary. `promote` refuses a stage until each upstream has reported the commit deployed for
the soak, and names the upstreams it waits for. Like Kargo's soak, it scores each stay of the commit in the
upstream: a stay is a run of gitops-platform `main` commits where `clusters/<upstream>/<component>/source` holds the
promoted commit, from the promotion merge to the commit that next changes that file (open while none does), so it
covers the later commits Argo CD synced. Within a stay, only `deployed/<upstream>/<component>` statuses created by
`gsuquet-cluster-<upstream>[bot]` count, ordered by time then ID; the stay is kept from its first success after its
last failure until the source changed, or now. The upstream passes when its longest stay reaches the soak, even if
the source has moved on since. Two rules are stricter than Kargo: the soak counts from the first success, not from the
promotion, and while the source still holds the commit, the open stay must have a status and its latest must be a
success, so a degraded or not yet reporting upstream blocks. A promotion that changes no manifest waits until
[#88](https://github.com/gsuquet/infra/issues/88) posts a status for it. "Now" is the local clock. With `merge: auto`,
it enables GitHub auto-merge (squash) on the pull request; with `manual`, a person merges. It refuses a promotion
commit without a signature, and after the push, one whose signature GitHub does not verify (three tries; an API
failure is reported apart from `verified: false` and its reason), naming the pushed branch to delete.
`--dry-run` prints the branch, the commit, the file, the stage with the status evidence of each upstream, the soak
and the merge mode, and pushes nothing. It checks once and never waits: run it again once the soak has passed.
`schemas:check` validates the pipelines and fails on an unknown cluster or component, an `after` that is not a stage of the file, a duplicate stage, a
cycle, a missing `default.yaml`, an enabled component whose pipeline has no stage for the cluster, or a stage whose
cluster or upstream does not enable the component; `schemas:test` checks that it does on copies of
`testdata/promotion/gitops`. `promote:test` runs `promote` on that fixture, in local infra and gitops-platform
repositories, with `GH` pointing at a gh stub that serves fixture statuses and records `gh pr create` and
`gh pr merge`, and a throwaway SSH signing key.

`mise run cluster:up <name>` creates a cluster from `clusters/<name>/` and bootstraps it once; `cluster:down <name>`
destroys it. `cluster:bootstrap --force [--only <component>] <name>` re-applies the bootstrap files, or one
component's, to recover a broken Argo CD; `--allow-unmerged`, which `cluster:up` passes for kind, renders this
checkout instead of reading gitops-platform `main`.

Work is tracked as GitHub issues.

## License

[LICENSE](LICENSE)
