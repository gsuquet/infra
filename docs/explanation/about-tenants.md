# About tenants

A tenant runs its applications from its own repositories, with manifests in
[`gsuquet/gitops-tenants`](https://github.com/gsuquet/gitops-tenants), on clusters infra runs. The isolation of a
tenant project explains what a tenant can deploy, and what is left behind when it leaves.

## How it works

A tenant is a file in `tenants/`, an OpenChoreo Namespace, and declares `projects:`, each an OpenChoreo
Project. A cluster lists the tenants it onboards in `cluster.yaml`.

```mermaid
flowchart LR
    tenant["tenants/tenant.yaml"] --> tc["tenants component"]
    tenant --> apps["argo-cd-apps component"]
    tc -->|per project| ns["Namespace tenant-project"]
    apps -->|per tenant| proj["AppProject"]
    apps -->|per project| app["Application"]
    app -->|syncs from| repo["gitops-tenants main"]
    app -->|into| ns
```

The tenant file feeds two components: one creates the namespaces, the other the Argo CD objects that fill them.

Per project, the `tenants` component renders the namespace `<tenant>-<project>`, which enforces Pod Security
`restricted`, carries the label `network.infra.gsuquet.com/policy: default-deny`, and holds a ResourceQuota and a
LimitRange, with their defaults in the component's `sources/values.yaml`.

A project that lists `secrets` also gets a SecretStore named `secrets` that reads only those seeded Secrets: see
[About seeded secrets](about-seeded-secrets.md).

An HTTPRoute of a project uses the Gateway `gateway` of the namespace `gateway`, which the `gateway` component renders.
Cloudflare Tunnel sends it every hostname that has no route of its own. Every other way to it would pass by the sign-in at
Cloudflare:

* Its Service needs an address to be ready, so it gets one that no network routes to, 192.0.2.1, and refuses every
  caller from outside the cluster.
* The CiliumClusterwideNetworkPolicy `allow-only-cloudflared-to-gateways` refuses every pod but those of the namespace
  `cloudflared` and those on the network of the node, which Pod Security refuses to tenants. It counts for every Gateway of
  a cluster with this component.
* `allow-gateways-into-tenants` lets the Gateway into the namespaces that carry the label `infra.gsuquet.com/tenant`.
  Cilium also checks the egress of the caller against the pod behind the Gateway, so `allow-cloudflared-to-tenants` lets
  cloudflared out to them.

To put the Gateway on a cluster, set `gatewayAPI.xffNumTrustedHops` to 1 in its `cilium` values, so that an app sees that
its visitor came by HTTPS. Promote `cilium`, `gateway` and `tenants`, then `argo-cd-apps`, and only then apply
`accounts/cloudflare`, which leads the tunnel to it.

Per tenant, `argo-cd-apps` renders an AppProject limited to gitops-tenants and the tenant's project namespaces, with
no cluster-scoped resource and only the namespaced kinds its template lists: workloads, Services, ConfigMaps,
Secrets, ServiceAccounts, PersistentVolumeClaims, HorizontalPodAutoscalers, NetworkPolicies, HTTPRoutes and
ExternalSecrets. Per
project, it renders an Application that syncs the `*.yaml` files of `clusters/<cluster>/<tenant>/<project>/` from
gitops-tenants `main`.

`schemas:check` rejects a project namespace that starts with `kube-`, is `local-path-storage`, is the name or the
namespace of a catalog component, or is the namespace of another tenant's project.

## Why it works this way

**The kind list is in the template.** No cluster value can widen it, so a cluster file cannot grant a tenant
cluster-scoped resources or a kind the platform did not review.

**Namespaces outlive their project.** Removing a project or a tenant deletes its Application, which leaves the
synced objects in place (`cascadeDelete` is false), and keeps its namespace, ResourceQuota and LimitRange
(`Prune=false,Delete=false`). Deleting a namespace deletes its data: a person does it on purpose. Until then,
`tenants` stays OutOfSync.

**The `include` pattern keeps the source a directory.** Argo CD drops an empty `directory` block, so
`directory.include: "*.yaml"` keeps the Application a plain directory source.

**The LimitRange fills in limits it does not check.** A container whose request exceeds a default limit (200m CPU,
256Mi memory, 2Gi ephemeral storage) must set its own limit, or the pod is rejected.

**A failed sync is not retried on the same commit** once its retries are spent: automated sync waits for a manual
sync, or for a commit that changes the manifests.

**The first tenant of a cluster needs `tenants` promoted first,** so that its path exists in gitops-platform when the
root creates the `tenants` Application. Inside the root sync, the waves create the namespaces before the tenant
Applications.

## What is not enforced yet

* The default-deny network policy for the labelled namespaces:
  [#82](https://github.com/gsuquet/infra/issues/82).
* Admission policies that refuse ExternalName Services and blocking PodDisruptionBudgets: [#83](https://github.com/gsuquet/infra/issues/83).
* Tenant Applications syncing as a per-tenant ServiceAccount:
  [#81](https://github.com/gsuquet/infra/issues/81).

## Related

* [About GitOps delivery](about-gitops-delivery.md): the sync waves.
* [`gsuquet/gitops-tenants`](https://github.com/gsuquet/gitops-tenants): the tenant manifests.
