# CLAUDE.md

Read [`README.md`](README.md) before structural changes.

## Rules for agents

* No comments: a comment that seems needed means the design is wrong. Only `# vX.Y.Z` pin comments and tool
  directives (`#MISE`, `#USAGE`, `# shellcheck`, `# yaml-language-server`, shebangs) stay.
* Never run `pass-cli`, so never `mise run tf` or `mise run tf:read`.
* Terraform is read-only for agents: `terraform init -backend=false` and `terraform validate` only (or
  `mise run lint:terraform`). Never `apply`, `destroy`, `import`, `state` or anything that reads or writes remote
  state or calls Cloudflare.
* Terraform tests run only through `mise run terraform:test`, which refuses a test without a `mock_provider` for
  each required provider and runs with credentials and Docker unreachable.
* Only exception: a throwaway local kind cluster for tests. `apply` and `destroy` (directly or through
  `mise run cluster:up|down`) are allowed on a kind cluster root with local state, no remote backend and no
  credentials. Delete the cluster afterwards.
* Public repository: never write employer or client names, nor words that label a context as work or
  personal. Before each commit, check `git grep` for them.
* Pin every tool in mise (with lockfile) and every GitHub Action and pre-commit hook by commit SHA with a version
  comment.
* Conventional commits; pre-commit hooks must pass, never `--no-verify`.
* Work is tracked as GitHub issues.
