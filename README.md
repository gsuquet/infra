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
  as PreSync hooks in Argo CD.
* **GitOps**: one vanilla, self-managed Argo CD per cluster, applying rendered manifests with sync waves. `infra`
  stores no rendered output. The render puts every CRD in wave -1 and marks it `Prune=false,Delete=false`: Argo
  CD never deletes a CRD, so the custom resources of its kind survive an Application deletion. A CRD removed
  upstream is left behind and keeps its Application OutOfSync; delete it by hand once no custom resource of its
  kind remains. A component's `syncWave` (default 1) orders its Application: cilium and cert-manager (wave 2)
  start after the wave-1 Applications are Healthy. Tenant Applications and the root Application take the wave
  after the highest component wave: tenants sync after the platform, and the root's own health never gates the
  sync of a later wave.
* **Catalog**: components in `gitops/components/`, enabled per cluster in `cluster.yaml`. A component's default
  values live in `sources/values.yaml`; `cluster.yaml` overrides them, and `manifests:render` sets
  `gitops.cluster` and `gitops.tenants` last. Baseline:
  `gateway-api` (not GKE, which owns its CRDs), `cilium` (not GKE), `argo-cd`, `argo-cd-apps`, `cert-manager`,
  `tenants`. `manifests:render` fails when two components of a cluster render the same Namespace.
* **Networking**: Cilium with kube-proxy replacement (GKE: Dataplane V2), Gateway API with one CRD owner,
  public exposure through Cloudflare Tunnel. A cluster-wide default-deny network policy is planned
  ([#82](https://github.com/gsuquet/infra/issues/82)) for the namespaces labelled
  `network.infra.gsuquet.com/policy: default-deny`; nothing enforces the label yet.
* **Tenants**: application code in its own repositories, rendered tenant manifests in
  [`gsuquet/gitops-tenants`](https://github.com/gsuquet/gitops-tenants), promoted by Kargo with git-only steps,
  onboarded from `gitops/tenants/`. A tenant is an OpenChoreo Namespace and declares `projects:`, each an
  OpenChoreo Project. A cluster lists the tenants it onboards in `cluster.yaml`. Per project, the `tenants`
  component renders the namespace `<tenant>-<project>`, labelled for the planned default-deny policy and enforcing
  Pod Security `restricted`, with a ResourceQuota and a LimitRange (defaults in its `sources/values.yaml`).
  `schemas:check` rejects a project namespace that starts with `kube-`, is `local-path-storage`, the name or
  namespace of a catalog component, or the namespace of another tenant's project. `argo-cd-apps` renders one
  AppProject per tenant, limited to gitops-tenants and the tenant's project namespaces, without cluster-scoped
  resources, ResourceQuotas, LimitRanges, Roles or RoleBindings, and one Application per project syncing the plain
  `*.yaml` manifests of `clusters/<cluster>/<tenant>/<project>/` from gitops-tenants `main` (Argo CD drops an
  empty `directory`, so the `include` pattern keeps the source a plain directory). Removing a project or a tenant
  deletes its Application, which leaves the synced objects in place (`cascadeDelete` is false), and keeps its
  namespace, ResourceQuota and LimitRange (`Prune=false,Delete=false`): delete the namespace by hand.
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
gitops/tenants/            one file per tenant
testdata/                  GitOps fixture, its expected render in testdata/expected/, and invalid roots in
                           testdata/invalid-gitops/ that schemas:check or manifests:render must reject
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
needs `--commit <sha>`. `manifests:test` renders `testdata/gitops` with the catalog's argo-cd-apps and tenants, checks
the CRD Prune/Delete override warnings, validates the render without the Applications, then compares it with
`testdata/expected/` (`--update` rewrites them). It also renders each root of `testdata/invalid-gitops/` that has an
`expected-render-error` file and fails unless the render fails with that message; `schemas:check` does the same
with `expected-schemas-check-error`.

The `gateway-api` component vendors the standard channel of the Gateway API release that mise pins as
`github:kubernetes-sigs/gateway-api`: `mise run vendor:gateway-api` replaces the chart's `crds/` and `templates/`,
which hold nothing else, with the split of its `standard-install.yaml`, and `--check`, which CI runs with
`vendor:test`, fails when any file there is missing, edited or added, or when the chart holds anything besides
`Chart.yaml` without dependencies, `crds/` and `templates/`.
Every Gateway API bump from Renovate fails CI until someone runs `mise run vendor:gateway-api` on its branch,
because the self-hosted Renovate runner allows no `postUpgradeCommands`.

`mise run promote <cluster> <component> [--to <commit>] [--dry-run]` opens a
[gitops-platform](https://github.com/gsuquet/gitops-platform) pull request that sets
`clusters/<cluster>/<component>/source` to an infra commit of `origin/main` (default: its tip); `--dry-run` prints
the branch, the commit and the file, and pushes nothing.

`mise run cluster:up <name>` creates a cluster from `clusters/<name>/` and bootstraps it once; `cluster:down <name>`
destroys it. `cluster:bootstrap --force [--only <component>] <name>` re-applies the bootstrap files, or one
component's, to recover a broken Argo CD; `--allow-unmerged`, which `cluster:up` passes for kind, renders this
checkout instead of reading gitops-platform `main`.

Work is tracked as GitHub issues.

## License

[LICENSE](LICENSE)
