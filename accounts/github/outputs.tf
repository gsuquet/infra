output "repository_urls" {
  description = "Address of each repository, keyed by name"
  value       = { for name, repository in module.repository : name => repository.html_url }
}
