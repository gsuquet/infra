# About seeded secrets

A cluster needs a few secrets that no generator can make: the Cloudflare Tunnel token, the VolSync R2 credentials,
a GHCR pull token, the Home Assistant admin token. A person seeds them into the cluster, and External Secrets serves
each one only to the namespaces granted it.

## How it works

```mermaid
flowchart LR
    env["clusters/cluster/secrets/name.env"] --> task["mise run cluster:secrets"]
    pass["Proton Pass"] --> task
    tf["accounts/cloudflare outputs"] --> task
    task -->|one Secret per file| ns["namespace secrets"]
    ns -->|Role: get on granted names| store["SecretStore secrets"]
    store --> es["ExternalSecret"]
```

Each file `clusters/<cluster>/secrets/<name>.env` is one Secret `<name>` of the `secrets` namespace, with one key per
line:

```text
TOKEN=terraform-output://accounts/cloudflare/tunnel_token
USERNAME=pass://<vault>/<item>/<field>
```

`mise run cluster:secrets <cluster>` reads every reference, through `pass-cli` for `pass://` and through
`terraform output -raw` in the account root, with its `pass/state.env`, for `terraform-output://`, then applies the
Secrets. It applies nothing when a reference is missing or empty, and never prints a value.

The `secrets` component owns the `secrets` namespace, in the first wave, with Pod Security `restricted` and a
default-deny network policy: no pod runs there.

A namespace reads seeded Secrets through a SecretStore named `secrets` in that namespace, with External Secrets'
Kubernetes provider, as the ServiceAccount `secrets-store`. A Role in the `secrets` namespace grants that
ServiceAccount `get` on the granted names only:

* a tenant project lists them under `secrets` in its tenant file, and the `tenants` component renders its store;
* a platform component lists them under `secretsStore.secrets` in its values and renders its own store, with the
  same objects as the `tenants` component's `_secrets-store.tpl`, as `cloudflared` does for `cloudflared-tunnel`.

```yaml
apiVersion: external-secrets.io/v1
kind: ExternalSecret
metadata:
  name: tunnel
spec:
  secretStoreRef:
    kind: SecretStore
    name: secrets
  target:
    name: tunnel
  data:
    - secretKey: token
      remoteRef:
        key: tunnel
        property: TOKEN
```

`schemas:check` rejects a seed file whose lines are not references, and a grant of a seeded Secret that the cluster
does not seed.

## Why it works this way

**Nothing at runtime lives outside the home network.** The cluster reads no cloud secret store: a person seeds the
Secrets once per rebuild. A real backend later replaces only the stores.

**Generated passwords are not seeded.** A password both sides of a cluster share comes from External Secrets'
`Password` generator, with `refreshPolicy: CreatedOnce` and an immutable target, so it never leaves the cluster.

**Argo CD never prunes the seeded Secrets.** No Application tracks them, so a sync leaves them in place; they carry the
label `app.kubernetes.io/managed-by: cluster-secrets`.

**External Secrets resolves the API server by name.** Its network policy allows DNS, so the stores reach
`kubernetes.default.svc` with the cluster CA of the `kube-root-ca.crt` ConfigMap.

## Related

* [About tenants](about-tenants.md): what isolates a tenant project.
* [`accounts/cloudflare`](../../accounts/cloudflare/README.md): the Terraform outputs that are seeded.
