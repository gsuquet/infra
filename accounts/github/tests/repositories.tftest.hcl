mock_provider "github" {}

override_resource {
  target = module.repository["atrium"].github_repository.this
}

override_resource {
  target = module.repository["gitops-platform"].github_repository.this
}

override_resource {
  target = module.repository["gitops-tenants"].github_repository.this
}

override_resource {
  target = module.repository["helm-charts"].github_repository.this
}

override_resource {
  target = module.repository["infra"].github_repository.this
}

override_resource {
  target = module.repository["atrium"].github_actions_repository_permissions.this
}

override_resource {
  target = module.repository["gitops-platform"].github_actions_repository_permissions.this
}

override_resource {
  target = module.repository["gitops-tenants"].github_actions_repository_permissions.this
}

override_resource {
  target = module.repository["helm-charts"].github_actions_repository_permissions.this
}

override_resource {
  target = module.repository["infra"].github_actions_repository_permissions.this
}

override_resource {
  target = module.repository["atrium"].github_workflow_repository_permissions.this
}

override_resource {
  target = module.repository["gitops-platform"].github_workflow_repository_permissions.this
}

override_resource {
  target = module.repository["gitops-tenants"].github_workflow_repository_permissions.this
}

override_resource {
  target = module.repository["helm-charts"].github_workflow_repository_permissions.this
}

override_resource {
  target = module.repository["infra"].github_workflow_repository_permissions.this
}

override_resource {
  target = module.repository["atrium"].github_repository_ruleset.main
}

override_resource {
  target = module.repository["gitops-platform"].github_repository_ruleset.main
}

override_resource {
  target = module.repository["gitops-tenants"].github_repository_ruleset.main
}

override_resource {
  target = module.repository["infra"].github_repository_ruleset.main
}

run "it_holds_the_technical_repositories" {
  command = plan

  assert {
    condition     = keys(module.repository) == ["atrium", "gitops-platform", "gitops-tenants", "helm-charts", "infra"]
    error_message = "The root must hold the five technical repositories and no other."
  }
}

run "every_repository_has_the_common_checks" {
  command = plan

  assert {
    condition     = alltrue([for name, repository in module.repository : length(setsubtract(local.common_checks, repository.required_checks)) == 0])
    error_message = "Each repository must require the common checks."
  }
}

run "the_deployments_have_their_environments" {
  command = plan

  assert {
    condition = { for name, repository in module.repository : name => repository.environments if length(repository.environments) > 0 } == {
      "atrium"         = tolist(["production"])
      "gitops-tenants" = tolist(["cloudflare"])
    }
    error_message = "The jobs of atrium and gitops-tenants name these environments."
  }
}
