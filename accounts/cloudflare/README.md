# Cloudflare account

OpenTofu root managing the foundation of the Cloudflare account:

- the R2 bucket holding OpenTofu states;
- the R2 bucket VolSync backs volumes up to, and an account API token that reads and writes its objects only, exposed as S3 credentials;
- the R2 bucket holding the OpenTofu state of [`gsuquet/gitops-tenants`](https://github.com/gsuquet/gitops-tenants), and an account API token that reads and writes its objects only;
- the account API token that the configuration of gitops-tenants acts with;
- one `domain` module instance ([`modules/cloudflare-zone`](../../modules/cloudflare-zone)) per entry in `terraform.tfvars`: zone, baseline settings, DNSSEC, CAA, Proton Mail records;
- the Zero Trust foundation: organization, identity providers without a secret (one-time PIN, passkeys, Cloudflare account), Access groups, reusable policies (`<audience>-<tier>`, and `internet-open`, which lets everyone in without a sign-in, and `deployment-<component>`, which lets in the check of a deployment), and the account-wide applications (catch-all per domain, WARP login, App Launcher).

Application Workers, R2 buckets and Access applications belong to the tenant layer.
The tokens that this configuration creates are stored in its state, so the states are [encrypted](#encryption-of-the-states).

## Manual prerequisites

1. **Zero Trust onboarding**, in the dashboard: choose the team name and the Free plan. Payment details are required even on Free. Set `zero_trust_team_name` in `terraform.tfvars`.
2. **OAuth identity providers** (GitHub, Google, LinkedIn), in the dashboard (Zero Trust → Settings → Authentication). Not managed here: their `client_secret` is not write-only in provider 5.28.1, so OpenTofu would store it in state. Each needs an OAuth app at the provider with the redirect URL `https://<team>.cloudflareaccess.com/cdn-cgi/access/callback`; LinkedIn also needs the "Sign In with LinkedIn using OpenID Connect" product. Every provider can sign the owner in: add only the ones you use.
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

## State of gitops-tenants

The configuration of gitops-tenants runs in GitHub Actions, so it gets no key to the states of this repository.
`cloudflare_r2_bucket.tenants_state` holds its state alone, and `cloudflare_account_token.tenants_state` reads and writes only the objects of that bucket, as for VolSync.
A variable validation refuses the name of another bucket of this configuration.

[`accounts/github`](../github) stores the outputs `tenants_state_r2_*` as secrets of the environment `cloudflare` of gitops-tenants, and says how to rotate them.

## Encryption of the states

A Worker can bind every R2 bucket of its account, so a stolen token of one app could reach the states. OpenTofu therefore [encrypts](https://opentofu.org/docs/language/state/encryption/) each state and each saved plan before it leaves the computer, with a key that Cloudflare never sees.

| State | Key | Where it is |
|---|---|---|
| This repository, bucket `terraform-state` | `state-encryption-key` in Proton Pass | `pass/state.env` gives it to OpenTofu as `TF_VAR_state_encryption_key` |
| gitops-tenants, bucket `terraform-state-tenants` | `random_bytes.tenants_state_encryption_key` in [`accounts/github`](../github) | The secret `STATE_ENCRYPTION_KEY` of its environment `cloudflare` |

- Each root with a remote state has the same `encryption.tf`. With `enforced`, OpenTofu refuses to read or write a state in plain text. `accounts/github` also opens the state of this root with it, so the names `pbkdf2.state` and `aes_gcm.state` must stay the same in all of them.
- **Whoever loses the first key loses the states of this repository**, and imports everything again. Keep a second copy of it outside Proton Pass. The key of gitops-tenants is in the state of `accounts/github`.
- A new key cannot open what an old one wrote. To replace a key, first let OpenTofu [read with the old one and write with the new one](https://opentofu.org/docs/language/state/encryption/#key-and-method-rollover). Do not replace `random_bytes.tenants_state_encryption_key` before that.
- Encryption stops nobody from deleting or overwriting a state, and R2 keeps no older version.
- `mise run states:encrypt` encrypts the states that Terraform wrote in plain text. It keeps an encrypted copy under `before-encryption/`.

## Token of gitops-tenants

`cloudflare_account_token.tenants` is the token that the job `cloudflare` of gitops-tenants acts with. It holds `Workers Scripts Write`, `D1 Write`, `Access: Apps and Policies Write`, `Access: Service Tokens Write`, `Account API Tokens Write` and `Cloudflare Tunnel Read` on this account, and `DNS Write` and `Zone Read` on the zones of `domains`.
The tunnel and the names are for the components that run on a cluster: the job finds the tunnel and makes the name that leads to it.
A new type of storage in gitops-tenants may need another permission group: add its ID to `tenants_permission_group_ids` in [`locals.tf`](locals.tf). `GET /accounts/<account_id>/tokens/permission_groups` lists them.

With `Account API Tokens Write`, the job makes one token for each repository that deploys, which can edit the Workers of that repository alone. A token that makes tokens can be worth the whole account, so treat this one like the write token. Before you apply this right, [encrypt the states](#encryption-of-the-states).

Cloudflare gives a token no right that its creator lacks. If it refuses this one, give the write token the same rights.
[`accounts/github`](../github) stores the token as a secret of gitops-tenants, and says how to rotate it.

## Check of a deployment

The deployment of a component looks at the component after it, and a sign-in would stop it. For each name in `checked_deployments`, a service token `deployment-<component>` passes the sign-in of that component only: the configuration of gitops-tenants gives the policy of the same name to that component.
Creating it needs `Access: Service Tokens Write` on the write token.
The configuration of gitops-tenants now makes a pass for each repository by itself. Once it has run, no sign-in uses `deployment-atrium`: take `atrium` out of `checked_deployments`.

The token lasts one year. Before that, replace it with `mise run tf apply '-replace=cloudflare_zero_trust_access_service_token.deployment["<component>"]'` and apply `accounts/github`: a deployment whose check cannot pass the sign-in fails.

## Tests

`tests/*.tftest.hcl` run offline with `mock_provider "cloudflare"`: no credentials, no Cloudflare API, no remote state.

```sh
mise run terraform:test
```

## Usage

Credentials live in Proton Pass. `pass/*.env` hold only `pass://<vault>/<item>/<field>` references, which
`pass-cli run` resolves into the environment of the OpenTofu process alone, masking them in its output.

Item `cloudflare` of vault `personal`:

| Field | Value | Env file |
|---|---|---|
| `write-api-token` | account API token (write) | `write.env` |
| `read-api-token` | read-only twin | `read.env` |
| `account-id` | Cloudflare account ID | `write.env`, `read.env` |
| `state-access-key-id` | R2 token ID | `state.env` |
| `state-access-key-secret` | SHA-256 of the R2 token value | `state.env` |
| `state-endpoint-url` | `https://<account_id>.r2.cloudflarestorage.com` | `state.env` |
| `state-encryption-key` | `openssl rand -base64 32` | `state.env` |

```sh
pass-cli login
mise run tf init
mise run tf:read plan -lock=false     # read-only token, for review and agents
mise run tf apply
```

## Bootstrap (first apply only)

This configuration creates the R2 bucket that stores its own state, so the first apply runs on local state,
before the `state-*` fields exist, except `state-encryption-key`, which OpenTofu needs from the start:

```sh
grep encryption_key pass/state.env > bootstrap.env
printf 'terraform {\n  backend "local" {}\n}\n' > bootstrap_override.tf   # gitignored
pass-cli run --env-file pass/write.env --env-file bootstrap.env -- tofu init
pass-cli run --env-file pass/write.env --env-file bootstrap.env -- tofu apply   # creates the state bucket
rm bootstrap_override.tf bootstrap.env
# Create an R2 API token scoped to the bucket in the dashboard, store it in the state-* fields
mise run tf init -migrate-state       # copies local state into R2
rm terraform.tfstate terraform.tfstate.backup
```

The bucket has `prevent_destroy`, and R2 refuses to delete a non-empty bucket.
R2 has no object versioning: a corrupted state cannot be rolled back from the bucket.

To add a domain, add it to `domains` in `terraform.tfvars`, apply, then set the `zone_name_servers` output at the registrar.
