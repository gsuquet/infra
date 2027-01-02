# GitHub account

OpenTofu root managing the technical repositories of the platform: `atrium`, `gitops-platform`, `gitops-tenants`,
`helm-charts` and `infra`. Each one is an entry of `repositories` in [`locals.tf`](locals.tf), and an instance of
[`modules/github-repository`](../../modules/github-repository), which holds:

- the settings of the repository, its topics and the ways to merge a pull request;
- the ruleset `main`: signed commits, a pull request and green checks, with nobody who can bypass it;
- the ruleset `generated branches`, for a repository with `generated_branches`: nobody can delete or rewrite these branches.
  A job writes them with commits that nobody signs, so it asks for no pull request and no signature, and whoever can push to
  the repository can still add a commit;
- the ruleset `published tags`, for a repository with `immutable_tags`;
- the settings of GitHub Actions: actions pinned by commit, a token that reads only and approves nothing;
- the environments, which let in jobs on `main` alone.

`prevent_destroy` protects each repository.

## Secrets of the environments

OpenTofu fills them with the outputs of [`accounts/cloudflare`](../cloudflare), which it reads from the state of that root:

| Repository | Environment | Secrets |
|---|---|---|
| `gitops-tenants` | `cloudflare` | `CLOUDFLARE_ACCOUNT_ID`, `CLOUDFLARE_API_TOKEN`, `STATE_ENCRYPTION_KEY`, `STATE_ENDPOINT_URL`, `STATE_ACCESS_KEY_ID`, `STATE_SECRET_ACCESS_KEY` |

OpenTofu makes `STATE_ENCRYPTION_KEY` here. `prevent_destroy` protects it, because a new one could not open the state of
gitops-tenants. Provider 6.13.0 keeps these values in the state, which is
[encrypted](../cloudflare/README.md#encryption-of-the-states).

The configuration of [`gitops-tenants`](https://github.com/gsuquet/gitops-tenants) makes the environment `production` of `atrium` and
of every other repository that deploys a component, with its secrets.

## GitHub App of gitops-tenants

That configuration makes repositories as a GitHub App, which only a person can create:

1. Create a [GitHub App](https://github.com/settings/apps/new) without a webhook, for this account only, with read and write
   access to `Administration`, `Environments`, `Secrets` and `Variables`. Generate a private key.
2. Install it on `atrium` and `portfolio` only. GitHub adds each repository that the app makes. Never install it on `infra`,
   `gitops-platform`, `gitops-tenants` or `helm-charts`: `Administration` can take the rules of a repository away.
3. Store its three values. An apply here leaves them as they are.

    ```sh
    gh secret set REPOSITORIES_APP_ID --repo gsuquet/gitops-tenants --env cloudflare
    gh secret set REPOSITORIES_APP_INSTALLATION_ID --repo gsuquet/gitops-tenants --env cloudflare
    gh secret set REPOSITORIES_APP_KEY --repo gsuquet/gitops-tenants --env cloudflare < <downloaded key>.pem
    ```

4. Delete the downloaded key.

## Rotate the Cloudflare credentials

Replace the credential in `accounts/cloudflare`, then let this root bring the new value to GitHub:

```sh
mise run tf apply -replace=cloudflare_account_token.tenants
mise run tf:github apply
```

| Secrets | What to replace |
|---|---|
| `CLOUDFLARE_API_TOKEN` of `gitops-tenants` | `cloudflare_account_token.tenants` |
| `STATE_ACCESS_KEY_ID` and `STATE_SECRET_ACCESS_KEY` | `cloudflare_account_token.tenants_state` |

The old value stops working at the first command and GitHub has the new one after the second, so a job that starts in
between fails. A job that is cut while it applies may lose its state. So check that no `cloudflare` job runs, and stay
clear of its hourly start, at minute 17.

## Usage

OpenTofu acts as the account signed in to the GitHub CLI, so no other key is needed. The state lives in the R2 state
bucket of [`accounts/cloudflare`](../cloudflare), and `pass/state.env` links to its credentials file.

Apply `accounts/cloudflare` first: this root reads its outputs.

```sh
gh auth login
pass-cli login
mise run tf:github init
mise run tf:github plan
mise run tf:github apply
```

To add a repository, add it to `repositories` and apply. GitHub makes it public, with a first commit. If it exists
already, first bring it, and its ruleset `main`, into the state with `mise run tf:github import`.

For a private repository, set `private = true` in its entry. On GitHub Free, GitHub refuses the rulesets, the environments
and auto-merge of a private repository: [GitHub Pro](https://docs.github.com/en/get-started/learning-about-github/githubs-plans)
allows them. Outside an organization, GitHub scans no private repository for secrets, so the module leaves that out.

If an environment exists already with a rule for `main`, and GitHub refuses a second one, import the first with
`mise run tf:github import 'module.repository["<repository>"].github_repository_environment_deployment_policy.main["<environment>"]' <repository>:<environment>:<policy id>`.
`gh api repos/gsuquet/<repository>/environments/<environment>/deployment-branch-policies` shows its ID.

## What the provider cannot set

Set these once for each repository, with `gh`:

```sh
gh api -X PATCH repos/gsuquet/<repository> -f pull_request_creation_policy=collaborators_only
gh api -X PUT repos/gsuquet/<repository>/actions/permissions/fork-pr-contributor-approval -f approval_policy=all_external_contributors
```

## Tests

`tests/*.tftest.hcl` here and in the module run offline with `mock_provider "github"`: no credentials, no GitHub API, no
remote state.

```sh
mise run terraform:test
```
