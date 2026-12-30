# About promotion

`mise run promote` moves a component to a newer infra commit on one cluster, but only once the clusters upstream of
it have run that commit long enough. The rules of that gate explain why a promotion waits, and which statuses
unblock it.

## How it works

A promotion pipeline lists the stages of a component: `promotion/<component>.yaml`, or else
`promotion/default.yaml`, read from infra `origin/main`. Each stage names a `cluster`, its upstream stages
(`after`), a `soak` duration, `promote` (whether a new commit should start a promotion without a person; `promote` only prints it) and `merge`
(`auto` or `manual`, default `manual`).

```mermaid
flowchart TD
    start["promote cluster component"] --> each{"Each upstream passes?"}
    each -->|no| wait["Refuse, name the upstreams"]
    each -->|yes| push["Push signed branch, open PR"]
    push --> verified{"GitHub verifies the signature?"}
    verified -->|no| refuse["Refuse, name the branch"]
    verified -->|yes| merge{"merge: auto?"}
    merge -->|yes| auto["Enable squash auto-merge"]
    merge -->|no| person["A person merges"]
```

`promote` checks once and never waits: run it again once the soak has passed.

An upstream passes when one **stay** of the commit in it reaches the soak. A stay is a run of gitops-platform `main`
commits where `clusters/<upstream>/<component>/source` holds the promoted commit, from the promotion merge to the
commit that next changes that file, or open while none does. Within a stay, only the
`deployed/<upstream>/<component>` statuses created by `<app>[bot]` count, where `<app>` is the GitHub App that the
upstream's cluster file names on infra `origin/main`, `gsuquet-clusters` by default; they are ordered by time then
ID. The stay is scored from its first success after its last failure until the source changed, or now on the local
clock. The longest stay counts, even when the source has moved on since.

While the source still holds the commit, the open stay must have a status, and its latest must be a success.

`schemas:check` rejects a pipeline with an unknown cluster or component, an `after` that names no stage of the
file, a duplicate stage, a cycle, or a stage whose cluster or upstream does not enable the component. It also fails
when `default.yaml` is missing, when an enabled component has no stage for its cluster, or when a stage with
`merge: auto` waits for an upstream whose App another cluster also names.

## Why it works this way

**Stays, not single commits.** Argo CD posts no status on most commits that leave a component unchanged
([About deployed statuses](about-deployed-statuses.md#why-it-works-this-way)). A stay covers every later commit that
Argo CD synced with the same source, so the soak survives unrelated merges to gitops-platform.

**The soak counts from the first success.** It does not count from the promotion, so time spent failing or not
reporting proves nothing. The open-stay rule blocks a degraded upstream, or one that does not report
yet, even when an older stay passed.

**Signed commits only.** gitops-platform `main` accepts signed commits only. `promote` refuses a commit without a
signature, and after the push, one that GitHub does not verify, retrying three times and reporting an API failure
apart from `verified: false`.

**The gate reads infra `origin/main`.** An unmerged pipeline or App change cannot loosen the gate of a promotion.

**`merge: auto` needs an upstream with its own App.** A shared App proves that some cluster holding its key posted
the status, not which one. A person who merges can read the evidence, so a manual stage accepts it; an automatic
merge has only the status, so `schemas:check` requires that no other cluster can post as the upstream, and
`manifests:render` refuses the same state on `main`, should two pull requests that each pass the check reach it.
`promote` refuses a `merge: auto` stage while infra `origin/main` breaks the rule: gitops-platform renders the
promoted commit, not `main`, so its render passes even then.

**One runner, no Kargo.** Kargo was evaluated and dropped: the only long-lived cluster, `talos-hom-01`, has a stage
with no upstreams, so a promotion controller would have no pipeline to run, would live on the cluster it promotes to,
and would enforce a weaker gate than `promote`. Reconsider it once two long-lived clusters exist and one soaks before
the other.

## Related

* `mise run promote --help`: the flags.
* `mise run promote:test`: the gate on the fixture `tests/promote/three-stages`, with a gh stub.
