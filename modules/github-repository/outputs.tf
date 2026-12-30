output "html_url" {
  description = "Address of the repository"
  value       = github_repository.this.html_url
}

output "required_checks" {
  description = "Checks that must pass before a merge to main"
  value       = sort([for check in flatten(github_repository_ruleset.main.rules[*].required_status_checks[*].required_check[*]) : check.context])
}

output "generated_branches" {
  description = "Branches that a job writes and that nobody can rewrite or delete"
  value       = flatten(github_repository_ruleset.generated[*].conditions[*].ref_name[*].include)
}

output "environment_secrets" {
  description = "Names of the secrets of each environment"
  value = {
    for environment in keys(github_repository_environment.this) : environment => sort([
      for secret in github_actions_environment_secret.this : secret.secret_name if secret.environment == environment
    ])
  }
}
