# Cloudflare account

Terraform root managing the foundation of the Cloudflare account:

- the R2 bucket holding Terraform states;
- the R2 bucket VolSync backs volumes up to, and an account API token that reads and writes its objects only, exposed as S3 credentials;
- the R2 bucket holding the Terraform state of [`gsuquet/gitops-tenants`](https://github.com/gsuquet/gitops-tenants), and an account API token that reads and writes its objects only;
- one `domain` module instance ([`modules/cloudflare-zone`](../../modules/cloudflare-zone)) per entry in `terraform.tfvars`: zone, baseline settings, DNSSEC, CAA, Proton Mail records;
- the remotely managed Cloudflare Tunnel of the home cluster, its ingress routes to ClusterIP Services, a proxied CNAME per route, and its token as a sensitive output;
- the Zero Trust foundation: organization, identity providers without a secret (one-time PIN, passkeys, Cloudflare account), Access groups, reusable policies (`<audience>-<tier>`, and `internet-open`, which lets everyone in without a sign-in, and `deployment-<component>`, which lets in the check of a deployment), and the account-wide applications (catch-all per domain, WARP login, App Launcher).

Application Workers, R2 buckets and Access applications belong to the tenant layer.
No secret value is created by a resource of this configuration, except the VolSync token, the token of the gitops-tenants state and the tunnel token: such values are stored in state.
These are kept because each reaches one thing only, the objects of its own bucket or the connector of the tunnel, and the state bucket's token already reads every state here.

## Manual prerequisites

1. **Zero Trust onboarding**, in the dashboard: choose the team name and the Free plan. Payment details are required even on Free. Set `zero_trust_team_name` in `terraform.tfvars`.
2. **OAuth identity providers** (GitHub, Google, LinkedIn), in the dashboard (Zero Trust → Settings → Authentication). Not managed here: their `client_secret` is not write-only in provider 5.28.1, so Terraform would store it in state. Each needs an OAuth app at the provider with the redirect URL `https://<team>.cloudflareaccess.com/cdn-cgi/access/callback`; LinkedIn also needs the "Sign In with LinkedIn using OpenID Connect" product. Every provider can sign the owner in: add only the ones you use.
3. **Access group members and notification recipients**, in the gitignored `local.auto.tfvars`: `access_groups = { owner = { emails = [...] }, household = {...}, family = { emails = [...], includes = ["household"] } }` and `notification_emails = ["..."]`.
4. **Budget alert**, in the dashboard (Billing → Billable Usage → Create budget alert): one email when the usage-based spend of the billing period crosses a dollar threshold, e.g. R2 beyond its free tier. Not managed here: provider 5.29.0 and earlier lack the `billing_budget_alert` type.

## VolSync bucket

`cloudflare_r2_bucket.volsync` is separate from the state bucket: a variable validation refuses the same name.
`cloudflare_account_token.volsync` has one policy: the permission group `Workers R2 Storage Bucket Item Write`
(`2efd5506f9c8494dacb1fa10a3e7d5b6`, read, write and list objects) on the resource
`com.cloudflare.edge.r2.bucket.<account_id>_default_<bucket>` only, as
[R2 authentication](https://developers.cloudflare.com/r2/api/tokens/#access-policy) describes. The group ID is listed in
[Create API token via API](https://developers.cloudflare.com/basin-catalog/manage-catalogs/#create-api-token-via-api).

Its S3 credentials are sensitive outputs, for `mise run cluster:secrets` to seed as the restic credentials of VolSync.
R2 derives them from the token, as
[Get S3 API credentials from an API token](https://developers.cloudflare.com/r2/api/tokens/#get-s3-api-credentials-from-an-api-token)
documents:

| Output | Value |
|---|---|
| `volsync_r2_endpoint_url` | `https://<account_id>.r2.cloudflarestorage.com` |
| `volsync_r2_bucket_name` | bucket name, `volsync` by default |
| `volsync_r2_access_key_id` | token ID |
| `volsync_r2_secret_access_key` | SHA-256 of the token value |

Creating the token needs `Account API Tokens Write` on the write token. Rotate the credentials with
`mise run tf apply -replace=cloudflare_account_token.volsync`, then seed them again.

## Cloudflare Tunnel

`cloudflare_zero_trust_tunnel_cloudflared.this`, named `tunnel_name` (`talos-hom-01` by default), takes its
configuration from Cloudflare (`config_src = "cloudflare"`) and sets no `tunnel_secret`, so Cloudflare generates it.
`tunnel_routes` maps each public hostname to the ClusterIP Service it reaches:

```hcl
tunnel_routes = {
  "home.gsuquet.com" = { service = "http://home-assistant.smart-home-home-assistant.svc.cluster.local:8123" }
}
```

A validation refuses a service that is not `http(s)://<service>.<namespace>.svc.cluster.local:<port>`, and a hostname
that is not under exactly one key of `domains`. The ingress holds one rule per route, then one that
sends every other hostname to the [`gateway`](../../components/gateway/component.yaml) component, which answers 404 to
what no HTTPRoute names. gitops-tenants makes the CNAME of each address that leads there, so a new one changes nothing here.
Each route gets a proxied CNAME to `<tunnel id>.cfargotunnel.com` in the zone of its domain. Access applications for the
routes belong to the tenant layer.

The `tunnel_token` output is the connector token, which
[`cloudflare_zero_trust_tunnel_cloudflared_token`](https://registry.terraform.io/providers/cloudflare/cloudflare/latest/docs/data-sources/zero_trust_tunnel_cloudflared_token)
reads. `clusters/talos-hom-01/secrets/cloudflared-tunnel.env` seeds it, and the
[`cloudflared`](../../components/cloudflared/component.yaml) component runs the connector with it. Creating the tunnel
needs `Cloudflare Tunnel Write` on the write token, and its routes `DNS Write` on the zone. A route's namespace must
let the `cloudflared` namespace in, and the component lists it in `ciliumNetworkPolicies.originNamespaces`, unless the
cluster has the `gateway` component, which lets cloudflared out to every tenant project.

## State of gitops-tenants

The Terraform of gitops-tenants runs in GitHub Actions, so it gets no key to the states of this repository.
`cloudflare_r2_bucket.tenants_state` holds its state alone, and `cloudflare_account_token.tenants_state` reads and writes only the objects of that bucket, as for VolSync.
A variable validation refuses the name of another bucket of this configuration.

After the apply, create the environment `cloudflare` in gitops-tenants, limited to `main`, and store these outputs as its secrets.
`mise run tf output -raw <output>` prints one. `pass-cli` masks the account ID in what it prints, so write the endpoint by hand:

| Output | Secret |
|---|---|
| `tenants_state_r2_endpoint_url`: `https://<account_id>.r2.cloudflarestorage.com` | `STATE_ENDPOINT_URL` |
| `tenants_state_r2_access_key_id` | `STATE_ACCESS_KEY_ID` |
| `tenants_state_r2_secret_access_key` | `STATE_SECRET_ACCESS_KEY` |

Rotate them with `mise run tf apply -replace=cloudflare_account_token.tenants_state`, then store them again.

## Check of a deployment

The deployment of a component looks at the component after it, and a sign-in would stop it. For each name in `checked_deployments`, a service token `deployment-<component>` passes the sign-in of that component only: the Terraform of gitops-tenants gives the policy of the same name to that component.
Creating it needs `Access: Service Tokens Write` on the write token.
Store the token in the GitHub environment that deploys the component:

| Command | Secret |
|---|---|
| `mise run tf output -json deployment_client_ids` | `ACCESS_CLIENT_ID` |
| `mise run tf output -json deployment_client_secrets` | `ACCESS_CLIENT_SECRET` |

The token lasts one year. Before that, replace it with `mise run tf apply '-replace=cloudflare_zero_trust_access_service_token.deployment["<component>"]'` and store it again: a deployment whose check cannot pass the sign-in fails.

## Tests

`tests/*.tftest.hcl` run offline with `mock_provider "cloudflare"`: no credentials, no Cloudflare API, no remote state.

```sh
mise run terraform:test
```

## Usage

Credentials live in Proton Pass. `pass/*.env` hold only `pass://<vault>/<item>/<field>` references, which
`pass-cli run` resolves into the environment of the Terraform process alone, masking them in its output.

Item `cloudflare` of vault `personal`:

| Field | Value | Env file |
|---|---|---|
| `write-api-token` | account API token (write) | `write.env` |
| `read-api-token` | read-only twin | `read.env` |
| `account-id` | Cloudflare account ID | `write.env`, `read.env` |
| `state-access-key-id` | R2 token ID | `state.env` |
| `state-access-key-secret` | SHA-256 of the R2 token value | `state.env` |
| `state-endpoint-url` | `https://<account_id>.r2.cloudflarestorage.com` | `state.env` |

```sh
pass-cli login
mise run tf init
mise run tf:read plan -lock=false     # read-only token, for review and agents
mise run tf apply
```

## Bootstrap (first apply only)

This configuration creates the R2 bucket that stores its own state, so the first apply runs on local state,
before the `state-*` fields exist (hence `pass-cli run` without `pass/state.env`):

```sh
printf 'terraform {\n  backend "local" {}\n}\n' > bootstrap_override.tf   # gitignored
pass-cli run --env-file pass/write.env -- terraform init
pass-cli run --env-file pass/write.env -- terraform apply   # creates the state bucket
rm bootstrap_override.tf
# Create an R2 API token scoped to the bucket in the dashboard, store it in the state-* fields
mise run tf init -migrate-state       # copies local state into R2
rm terraform.tfstate terraform.tfstate.backup
```

The bucket has `prevent_destroy`, and R2 refuses to delete a non-empty bucket.
R2 has no object versioning: a corrupted state cannot be rolled back from the bucket.

To add a domain, add it to `domains` in `terraform.tfvars`, apply, then set the `zone_name_servers` output at the registrar.
