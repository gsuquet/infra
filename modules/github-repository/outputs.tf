output "html_url" {
  description = "Address of the repository"
  value       = github_repository.this.html_url
}

output "required_checks" {
  description = "Checks that must pass before a merge to main"
  value       = sort([for check in flatten(github_repository_ruleset.main.rules[*].required_status_checks[*].required_check[*]) : check.context])
}

output "environments" {
  description = "Environments that only jobs on main can use"
  value       = sort([for policy in github_repository_environment_deployment_policy.main : policy.environment])
}
