<picture>
  <source srcset="assets/logo/infra-dark.svg" media="(prefers-color-scheme: dark)">
  <img src="assets/logo/infra-light.svg" alt="The infra logo: a steel beam with a light inside" width="96" height="96">
</picture>

# infra

<https://github.com/gsuquet/infra>, owned by [Gabriel Suquet](https://github.com/gsuquet).

## Project description

With infra you can create Kubernetes clusters and declare the platform components each one runs. Terraform creates
the clusters (kind on a developer machine and Talos at home today, GKE planned) and the Cloudflare account that fronts them.
A catalog of Helm charts in `components/` is rendered to
[`gsuquet/gitops-platform`](https://github.com/gsuquet/gitops-platform), which each cluster's Argo CD syncs.

Unlike a repository that commits its rendered manifests, infra stores no rendered output: the render runs in
gitops-platform, and a promotion pipeline decides which commit reaches which cluster.

```mermaid
flowchart LR
    infra["infra: Terraform and catalog"]
    platform["gitops-platform: rendered manifests"]
    tenants["gitops-tenants: tenant manifests"]
    cluster["Cluster with Argo CD"]
    cloudflare["Cloudflare account"]
    infra -->|promote opens a PR| platform
    infra -->|Terraform creates| cluster
    infra -->|Terraform manages| cloudflare
    cluster -->|syncs platform| platform
    cluster -->|syncs tenant projects| tenants
    cluster -->|posts deployed statuses| platform
```

After the bootstrap, every change to a cluster goes through a gitops-platform pull request; only a recovery
re-applies the bootstrap.

## Who this project is for

This project is intended for platform operators who want to add a cluster or a component, change its values, and
promote it from one cluster to the next.

## Project dependencies

Before using infra, ensure you have:

* [mise](https://mise.jdx.dev/), which installs every other tool at the version pinned in
  [`.mise/config.toml`](.mise/config.toml) and its lockfile;
* the [GitHub CLI](https://cli.github.com/), signed in with write access to gitops-platform;
* a commit signing key configured in Git, since gitops-platform accepts signed commits only;
* Docker, for a kind cluster, and OpenSSL, for its `cluster:check`;
* [Proton Pass](https://proton.me/pass) CLI access to the vault that holds the Cloudflare tokens, for the
  Cloudflare account and the Terraform state of the Talos cluster only.

## Instructions for using infra

Get started with infra by rendering a cluster locally:

```sh
mise run manifests:render --cluster kind-loc-01
```

### Install infra

1. Clone the repository and install the pinned tools and the Git hooks.

    ```sh
    gh repo clone gsuquet/infra
    cd infra
    mise install
    pre-commit install --install-hooks
    pre-commit install --hook-type commit-msg
    ```

    `mise tasks` lists every task with what it does.

### Configure infra

1. Enable a component in the cluster file, and override its values under `values`, applied after its
   [values layers](docs/explanation/about-gitops-delivery.md#how-it-works):

    ```text
    clusters/<cluster>/                      one cluster: its cluster.yaml (target, availability, components and
                                             tenants) and the Terraform root that creates it
    clusters/<cluster>/secrets/<name>.env    references of the keys of one seeded Secret (mise run cluster:secrets)
    components/<component>/                  component.yaml (namespace, syncWave, podSecurity, singleReplicaWorkloads,
                                             requires)
                                             and sources/ (Helm chart, values)
    promotion/<component>.yaml               promotion stages of one component, else default.yaml
    tenants/<tenant>.yaml                    projects of one tenant
    github-apps/<app>.yaml                   App ID and installation ID of one GitHub App
    accounts/<provider>/                     Terraform root that configures the account at one provider
    modules/<provider>-<object>/             Terraform module named after what it creates, <provider> being one of
                                             its required_providers (mise run lint:terraform-modules)
    ```

2. Every cluster posts its deployed statuses as the GitHub App that `githubApp` of its `cluster.yaml` names, and
   as the shared App `gsuquet-clusters` when it names none. Put the private key of each App you use in
   `~/.config/infra/github-apps/<app>.pem`; without it, Argo CD syncs but posts no deployed status. Every App,
   shared or own, is installed only on gitops-platform with `commit statuses: write`, and its App ID and
   installation ID live in `github-apps/<app>.yaml`. A cluster that is the upstream of a stage with
   `merge: auto` needs its own App, `gsuquet-cluster-<cluster>` by convention: create it, add its file, and set
   `githubApp: <app>` in the cluster file.

3. Check the files against their schemas, and the `kindest/node` image of each kind cluster root against the
   `kubernetesVersion` of its `cluster.yaml`:

    ```sh
    mise run schemas:check
    ```

The Cloudflare account has its own credentials and prerequisites: see
[`accounts/cloudflare/README.md`](accounts/cloudflare/README.md).
The Talos cluster `talos-hom-01` is installed by hand once: see
[`clusters/talos-hom-01/README.md`](clusters/talos-hom-01/README.md).

### Run infra

1. Render and validate the clusters. The render writes `rendered/clusters/<cluster>/<component>/`, git-ignored,
   with a `source` file that holds the infra commit; it refuses a checkout with uncommitted changes.

    ```sh
    mise run manifests:render --cluster kind-loc-01
    mise run manifests:validate
    ```

    ```text
    Summary: 158 resources found in 158 files - Valid: 139, Invalid: 0, Errors: 0, Skipped: 19
    [INFO] 1 cluster(s) valid
    ```

2. Create a throwaway kind cluster from this checkout. `cluster:up` creates the `kind` Docker network when it is
   absent, runs Terraform, then hands the cluster to Argo CD once; `cluster:check` verifies it. Delete it when done.

    ```sh
    mise run cluster:up kind-loc-01
    mise run cluster:check kind-loc-01
    mise run cluster:down kind-loc-01
    ```

    A cluster with `clusters/<cluster>/secrets/` then needs its seeded Secrets, which only a person can read:
    `mise run cluster:secrets <cluster>`, once the `secrets` component has synced. See
    [About seeded secrets](docs/explanation/about-seeded-secrets.md).

    `cluster:up` adds the cluster to your kubeconfig (the first file of `KUBECONFIG`, else `~/.kube/config`) as the
    context `kind-<cluster>`, keeping the current context; switch with `kubectl config use-context kind-kind-loc-01`
    or kubectx. `cluster:down` removes it once Terraform destroyed the cluster, and keeps it when the destroy fails.

    `kind-loc-01` is `single-node`. `kind-loc-02` is `highly-available` on one control plane and two workers, so its
    `cluster:check` also checks replicas and PodDisruptionBudgets and drains a worker once every earlier check
    passes. Docker runs one of them at a time: `mise run cluster:down kind-loc-01` before `cluster:up kind-loc-02`,
    and the reverse.

3. Promote a merged commit to a cluster. `promote` opens a gitops-platform pull request that changes one `source`
   file, once the upstream stages have kept the commit deployed for their soak; `--dry-run` pushes nothing.

    ```sh
    mise run promote kind-loc-01 argo-cd --dry-run
    ```

    ```text
    branch:    promote/kind-loc-01/argo-cd/7ea8a91
    commit:    7ea8a918efab36ea8492ff0f5323298c5907e74c
    stage:     kind-loc-01 (promotion/default.yaml)
    upstreams: none
    merge:     manual
    [INFO] Dry run: nothing committed or pushed
    ```

    gitops-platform then renders the component at that commit: see its
    [README](https://github.com/gsuquet/gitops-platform#run-gitops-platform).

### Troubleshoot infra

| Issue | Solution |
|---|---|
| `cluster:kubeconfig` refuses a `kind-<cluster>` entry | It points elsewhere than a local kind endpoint: rename it, or pass `--force`. |
| The kubeconfig lists deleted kind clusters | `mise run cluster:kubeconfig --prune` removes and prints the `kind-*` entries that `kind get clusters` no longer lists; the previous file stays in `<file>.bak`. |
| `cluster:up` refuses the `kind` Docker network, or `cilium/gateway-answers-on-a-pool-address` reports an address outside it | The pools of the kind clusters lie in 172.18.0.0/16, the subnet that [`.mise/tasks/_lib/kind-network.sh`](.mise/tasks/_lib/kind-network.sh) declares. With no kind cluster running, `docker network rm kind`, then `cluster:up` creates it IPv4-only on that subnet. If Docker reports an overlap, remove or move the network that holds 172.18.0.0/16 (`docker network ls`, `docker network inspect`). Don't change the pool in the cluster file nor the subnet: every machine shares them. |
| On kind or Talos, pods of different nodes lose traffic, and `hubble observe --verdict DROPPED` in a Cilium agent shows `Traffic is unencrypted` | Strict ingress mode drops the pod traffic of a node whose WireGuard is not up. In each agent, `cilium-dbg status \| grep Encryption` must show `cilium_wg0` with one peer per other node. Never turn WireGuard on, or back on, in the same promotion as strict mode: promote `encryption.enabled: true` with `encryption.strictMode.ingress.enabled: false` first, then strict mode once every agent has rolled out. |
| A Renovate chart, Gateway API or local-path-provisioner bump fails CI | On its branch, run `vendor:gateway-api` (Gateway API) or `vendor:local-path-provisioner` (local-path-provisioner, whose chart upstream publishes in Git only), then `manifests:test --update`: Renovate runs no post-upgrade command. |
| Logging in to Argo CD as `admin` fails with `Account admin is disabled` | The `admin` account is off unless the cluster file sets `configs.cm.admin.enabled: true` under its `argo-cd` values, as `kind-loc-01` does; to turn it on, change the cluster file, merge, and promote `argo-cd` to that cluster. Without it, use `argocd --core` or `argocd admin dashboard` (the UI) with the cluster's kubeconfig; both act with your Kubernetes permissions. |
| On kind or Talos, Argo CD times out reaching a Git host, or the notifications controller GitHub | Add the name to `ciliumNetworkPolicies.repoServerHosts` or `notificationsHosts` under the `argo-cd` values of the cluster file, and promote `argo-cd`. If Argo CD cannot sync that change, `kubectl -n argocd delete ciliumnetworkpolicies.cilium.io default-deny` opens the namespace until Argo CD syncs the change and recreates the policy. |
| On kind or Talos, a Kargo Warehouse or Promotion times out reaching a Git host or API | Add the name to `ciliumNetworkPolicies.controllerHosts` under the `kargo` values of the cluster file, and promote `kargo`. |
| Argo CD is broken and cannot sync itself | `mise run cluster:bootstrap --force [--only <component>] <cluster>` re-applies the bootstrap files from gitops-platform `main`. |
| A component reports no `deployed/<cluster>/<component>` status | Check that `~/.config/infra/github-apps/<app>.pem` of the cluster's App existed at bootstrap, then re-run `cluster:bootstrap --force --only argo-cd`. |
| `schemas:check` or `manifests:render` refuses a stage with `merge: auto` after an upstream whose App another cluster names | Give the upstream its own App (Configure step 2), or set `merge: manual`: any cluster holding a shared key could post the upstream's statuses. |
| A cluster's new `githubApp` posts no status | Only `cluster:bootstrap` writes the key Secret: merge the change, promote `argo-cd` to the cluster, then run `mise run cluster:bootstrap --force --only argo-cd <cluster>`, which reads the App from the rendered `argocd-notifications-cm`. |
| `promote` reports an upstream's statuses as by other creators | Only `<app>[bot]` of the App the upstream names on infra `origin/main` counts: merge the cluster's `githubApp` change first, or wait for statuses by its new App. |
| An Application stays OutOfSync on a CRD removed upstream | Argo CD never deletes a CRD: delete it by hand once no resource of its kind remains. |
| A removed tenant project keeps its namespace | Delete the namespace by hand: Argo CD never deletes it, and `tenants` stays OutOfSync until then. |
| A tenant pod is rejected for its limits | Set explicit limits on a container whose requests exceed the LimitRange defaults (200m CPU, 256Mi memory, 2Gi ephemeral storage). |
| A tenant sync failed and does not retry | Sync it by hand, or push a commit that changes its manifests. |
| The first tenant of a cluster gets no Application | Promote `tenants` to the cluster before the tenant: the root needs its path. |

## Contributing guidelines

Every check is a mise task, and [`ci.yml`](.github/workflows/ci.yml) runs those that the changed files need on each
pull request. Run the same checks locally:

```sh
pre-commit run --all-files
mise run test
mise run lint:lock
```

Tests live beside what they test:

```text
tests/<name>/<case>/                     input and expected output of a case that <name>:test or <name>:check runs
components/<c>/tests/<name>/             cases of component <c> for the same task, never rendered
components/<c>/tests/cluster/<check>/check
                                         executable that cluster:check runs on a cluster that enables <c>, from
                                         the repository root, stdin /dev/null, with CLUSTER, CLUSTER_FILE,
                                         AVAILABILITY, TARGET, COMPONENT, COMPONENT_DIR, NAMESPACE, KUBECONFIG and
                                         CHECK_TIMEOUT_SECONDS (what is left of --timeout) set; non-zero fails
<terraform root or module>/tests/        Terraform test files with mocked providers, run offline by terraform:test, and
                                         by lint:terraform for the folders it checks
```

`mise run test` fails on a test folder no task runs.
`mise run manifests:test --update` rewrites its `expected/` folders.
Each pull request that changes GitOps files gets one comment, updated on each push, with the diff of the rendered
manifests of every cluster; `mise run manifests:diff --base origin/main` prints the same diff locally. Each revision
renders with its own tasks, so `--base` and `--head` run the code of those revisions, and the job fails when either
fails to render. The comment names the pull request head it describes, or the head that failed to render.
Terraform `plan` and `apply` stay local; CI runs `fmt`, `validate`, `terraform test` with mocked providers, tflint and
trivy only.

Use conventional commits and squash pull requests. Work is tracked in [issues](https://github.com/gsuquet/infra/issues).

## Additional documentation

How-to guides:

* [Move the smart home to Talos](docs/how-to/move-the-smart-home-to-talos.md): export the data from k3s, restore it
  on `talos-hom-01`, and the way back.

Explanation:

* [About GitOps delivery](docs/explanation/about-gitops-delivery.md): how a catalog change reaches a cluster, and
  how the bootstrap hands it to Argo CD.
* [About deployed statuses](docs/explanation/about-deployed-statuses.md): when Argo CD reports a component deployed
  or failed, and why some commits get no status.
* [About promotion](docs/explanation/about-promotion.md): how `mise run promote` scores the soak of an upstream.
* [About Kargo](docs/explanation/about-kargo.md): the Kargo resources rendered from the same pipelines, and how they
  differ from `promote`.
* [About tenants](docs/explanation/about-tenants.md): what isolates a tenant project.
* [About seeded secrets](docs/explanation/about-seeded-secrets.md): how a person seeds the few secrets of a cluster,
  and how a namespace reads only those granted to it.
* [About the MQTT broker](docs/explanation/about-the-mqtt-broker.md): how a tenant project gets a broker user, its
  topics and its credentials.

Related repositories:

* [`gsuquet/gitops-platform`](https://github.com/gsuquet/gitops-platform): the rendered manifests of every cluster.
* [`gsuquet/gitops-tenants`](https://github.com/gsuquet/gitops-tenants): the manifests of the tenant projects.

## How to get help

* [infra issues](https://github.com/gsuquet/infra/issues)

## Terms of use

infra is licensed under the [LICENSE](LICENSE).
