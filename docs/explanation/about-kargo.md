# About Kargo

The `kargo` component renders Kargo resources from the same promotion pipelines that `mise run promote` reads, so
that promotions can run without a person at the keyboard. No cluster runs it yet: its steps are tested offline
only, and the host prerequisites of [#93](https://github.com/gsuquet/infra/issues/93) come first.

## How it works

`kargo` installs the Kargo chart without the admin account and without the Argo CD and Argo Rollouts integrations;
Dex stays off and the external webhook server on, as the chart defaults. It is enabled only on the cluster that
hosts Kargo, beside `cert-manager`. For each component enabled on a cluster, it takes the component's pipeline with
only the stages whose cluster enables it, and renders, in the Project `platform`:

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

The controller signs its commits as `Kargo <kargo@infra.gsuquet.com>`, with the ASCII-armored GPG key without a
passphrase in `data.signingKey` of the Secret `kargo-git-signing-key`, in the namespace `kargo`.

## Why it works this way

**One pipeline file, two runners.** `promote` and Kargo read the same stages, so a pipeline can move to Kargo one
stage at a time.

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
