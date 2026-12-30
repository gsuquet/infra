# Cloudflare account

Terraform root managing the foundation of the Cloudflare account:

- the R2 bucket VolSync backs volumes up to, and an account API token that reads and writes its objects only, exposed as S3 credentials;
- the account API token that the Terraform of gitops-tenants acts with;
- one `domain` module instance ([`modules/cloudflare-zone`](../../modules/cloudflare-zone)) per entry in `terraform.tfvars`: zone, baseline settings, DNSSEC, CAA, Proton Mail records;
- the Zero Trust foundation: organization, identity providers without a secret (one-time PIN, passkeys, Cloudflare account), Access groups, reusable policies (`<audience>-<tier>`, and `internet-open`, which lets everyone in without a sign-in, and `deployment-<component>`, which lets in the check of a deployment), and the account-wide applications (catch-all per domain, WARP login, App Launcher).

Application Workers, R2 buckets and Access applications belong to the tenant layer.
The tokens that this configuration creates are stored in its state, so whoever reads the state can use them.

## Manual prerequisites

1. **Zero Trust onboarding**, in the dashboard: choose the team name and the Free plan. Payment details are required even on Free. Set `zero_trust_team_name` in `terraform.tfvars`.
2. **OAuth identity providers** (GitHub, Google, LinkedIn), in the dashboard (Zero Trust → Settings → Authentication). Not managed here: their `client_secret` is not write-only in provider 5.28.1, so Terraform would store it in state. Each needs an OAuth app at the provider with the redirect URL `https://<team>.cloudflareaccess.com/cdn-cgi/access/callback`; LinkedIn also needs the "Sign In with LinkedIn using OpenID Connect" product. Every provider can sign the owner in: add only the ones you use.
3. **Access group members and notification recipients**, in the gitignored `local.auto.tfvars`: `access_groups = { owner = { emails = [...] }, household = {...}, family = { emails = [...], includes = ["household"] } }` and `notification_emails = ["..."]`.
4. **Budget alert**, in the dashboard (Billing → Billable Usage → Create budget alert): one email when the usage-based spend of the billing period crosses a dollar threshold, e.g. R2 beyond its free tier. Not managed here: provider 5.29.0 and earlier lack the `billing_budget_alert` type.

## VolSync bucket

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

## Terraform states

The states live in a Cloudflare account of their own, because a Worker can bind every R2 bucket of its account. That
account holds nothing else: no domain, no Worker and no API token but these two, so Terraform does not manage it.

| Bucket | Holds | Token, `Object Read & Write` on that bucket alone |
|---|---|---|
| `terraform-state` | The states of this repository | In Proton Pass, for a person |
| `terraform-state-tenants` | The state of [`gsuquet/gitops-tenants`](https://github.com/gsuquet/gitops-tenants) | In Proton Pass, and [`accounts/github`](../github) stores it in the environment `cloudflare` of gitops-tenants |

To set it up, create an [additional free account](https://developers.cloudflare.com/fundamentals/account/create-account/#create-an-additional-free-account),
turn R2 on, which asks for a payment method, and create both buckets without a jurisdiction. Then create both tokens as
[account API tokens of R2](https://developers.cloudflare.com/r2/api/tokens/). To replace a token, create the new one, change its
fields in Proton Pass, run `mise run tf:github apply` for the one of gitops-tenants, then delete the old one.

R2 has no object versioning: a corrupted state cannot be rolled back from the bucket.

## Token of gitops-tenants

`cloudflare_account_token.tenants` is the token that the job `cloudflare` of gitops-tenants acts with. It holds `Workers Scripts Write`, `D1 Write`, `Access: Apps and Policies Write`, `Access: Service Tokens Write` and `Account API Tokens Write` on this account, and `Zone Read` on the zones of `domains`.
A new type of storage in gitops-tenants may need another permission group: add its ID to `tenants_permission_group_ids` in [`locals.tf`](locals.tf). `GET /accounts/<account_id>/tokens/permission_groups` lists them.

With `Account API Tokens Write`, the job makes one token for each repository that deploys, which can edit the Workers of that repository alone. A token that makes tokens can be worth the whole account, so treat this one like the write token. The [Terraform states](#terraform-states) must not come back to this account while it exists.

Cloudflare gives a token no right that its creator lacks. If it refuses this one, give the write token the same rights.
[`accounts/github`](../github) stores the token as a secret of gitops-tenants, and says how to rotate it.

## Check of a deployment

The deployment of a component looks at the component after it, and a sign-in would stop it. For each name in `checked_deployments`, a service token `deployment-<component>` passes the sign-in of that component only: the Terraform of gitops-tenants gives the policy of the same name to that component.
Creating it needs `Access: Service Tokens Write` on the write token.
The Terraform of gitops-tenants now makes a pass for each repository by itself. Once it has run, no sign-in uses `deployment-atrium`: take `atrium` out of `checked_deployments`.

The token lasts one year. Before that, replace it with `mise run tf apply '-replace=cloudflare_zero_trust_access_service_token.deployment["<component>"]'` and apply `accounts/github`: a deployment whose check cannot pass the sign-in fails.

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

Item `terraform-states` of the same vault, for the [account that keeps the states](#terraform-states):

| Field | Value | Env file |
|---|---|---|
| `endpoint-url` | `https://<account_id>.r2.cloudflarestorage.com` | `state.env`, `secrets.env` of `accounts/github` |
| `access-key-id`, `access-key-secret` | S3 credentials for `terraform-state` | `state.env` |
| `tenants-access-key-id`, `tenants-access-key-secret` | S3 credentials for `terraform-state-tenants` | `secrets.env` of `accounts/github` |

```sh
pass-cli login
mise run tf init
mise run tf:read plan -lock=false     # read-only token, for review and agents
mise run tf apply
```

To add a domain, add it to `domains` in `terraform.tfvars`, apply, then set the `zone_name_servers` output at the registrar.
