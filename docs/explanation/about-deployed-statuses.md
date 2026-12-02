# About deployed statuses

Each cluster's Argo CD posts the commit status `deployed/<cluster>/<component>` on gitops-platform commits. The
promotion gate and Kargo read these statuses to decide whether an upstream cluster runs a commit, so their rules
explain why a commit can carry a success, a failure, or nothing.

## How it works

Argo CD notifications evaluate each Application of the `platform` project, once Argo CD has reconciled it after
its last operation finished: a status can come up to one reconcile late. A status lands on one of two revisions,
never on both:

* `syncResult.revision`, the commit of the last sync;
* `sync.revision`, a later commit that no sync ran on, such as a promotion that changes only `source`, or a change
  that touches only a hook.

| Revision | State | When |
|---|---|---|
| `syncResult.revision` | `success` | the sync Succeeded and the Application is Healthy, unless it is Synced at a later revision |
| `syncResult.revision` | `failure` | the sync Succeeded and it is Degraded, unless `sync.revision` is a later commit |
| `syncResult.revision` | `failure` | the sync Failed or Errored |
| `sync.revision` | `success` | no sync yet, or the last one Succeeded, and it is Synced and Healthy |
| `sync.revision` | `failure` | no sync yet, or the last one Succeeded, and it is Degraded, whatever its sync status |

Progressing, Missing, Unknown and Suspended post nothing. Each row posts once per change of sync, revision or
health. An Application Degraded at a `sync.revision` that is not a commit, such as `main` while its sync status is
Unknown, posts its failure on `syncResult.revision` when its last sync Succeeded; with no sync yet, it posts
nothing.

The root Application posts nothing: `argo-cd-apps` labels it `infra.gsuquet.com/root-application: "true"`, and the
default subscription selects `infra.gsuquet.com/root-application!=true`.

Argo CD signs in as the GitHub App that `githubApp` of the cluster file names, `gsuquet-clusters` by default,
shared by every cluster that names none. Its App ID and installation ID live once in `gitops/github-apps/<app>.yaml`;
`manifests:render` sets them as `gitops.cluster.githubApp`, and `cluster:bootstrap` reads its key from
`~/.config/infra/github-apps/<app>.pem`. A reader, `promote` or Kargo, counts a `deployed/<cluster>/<component>`
status only when `<app>[bot]` of the App that cluster names created it.

## Why it works this way

**A commit that changes no manifest still gets a status.** Argo CD runs no sync on it, so a status keyed on syncs
alone would leave a promotion that changes only `source` waiting forever. The `sync.revision` rows cover it. A
change that touches only a hook is in the same case: the hook does not run, and the status still posts. The only
hook rendered today, argo-helm's `redis-secret-init`, is harmless to skip.

**A failure lands in the open stay.** A Degraded Application reports on its latest commit whatever its sync status,
so the gate sees the failure on the commit it is scoring instead of on an older one.

**Some commits get no status.** A commit that leaves a Synced component unchanged gets a status only when it is
`main` HEAD at a reconcile. Commits that land between two reconciles get none; the gate scores stays, not single
commits, so it does not need them.

**One shared App by default.** The context names the cluster, and one App installed only on gitops-platform is one
key to create, rotate and keep, whatever the number of clusters. The cost: every cluster holding that key can post the
statuses of any other. That is harmless while a person merges each promotion, so a cluster needs its own App only
when it is the upstream of a stage with `merge: auto`, where its statuses alone merge a promotion. `schemas:check`
and `manifests:render` refuse such a stage while another cluster names the upstream's App, and `schemas:check`
refuses two App files with the same App ID.

**The root is excluded** because it mirrors its children's health on a long-lived revision: its statuses would
prove nothing about a component.

## Limits

* GitHub refuses more than 1000 statuses per commit and context. A self-heal drift loop posts one success per sync:
  with the v3.6.3 backoff (2s, factor 3, capped at 300s), about 288 a day, which reaches the cap in about 3.5 days.
  A health flap on a long-lived revision also counts toward it.
* A failed send, a refused one included, is never retried under the same key; the next change of sync, health or
  revision posts again.
* The engine keeps the last 100 notified keys per Application, so after many no-op commits it can post the success
  of an old `syncResult.revision` again. The gate gains nothing from it.
* The gate does not yet fail closed when an upstream stops reporting:
  [#94](https://github.com/gsuquet/infra/issues/94).

`mise run manifests:test` checks each condition offline, with `argocd admin notifications trigger run` on the
Applications of `gitops/components/argo-cd/tests/manifests/notifications/applications/`. That command neither
deduplicates nor evaluates the subscription selector, so how often a status is posted is not tested, and the root
exclusion is checked on the render instead.

## Related

* [About promotion](about-promotion.md): how the gate scores these statuses.
* [About GitOps delivery](about-gitops-delivery.md): where the GitHub App IDs and key come from.
