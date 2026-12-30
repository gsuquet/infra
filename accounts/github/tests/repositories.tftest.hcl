mock_provider "github" {}
mock_provider "random" {}

override_data {
  target = data.terraform_remote_state.cloudflare
  values = {
    outputs = {
      account_id                         = "account-id"
      tenants_api_token                  = "api-token"
      tenants_state_r2_access_key_id     = "access-key-id"
      tenants_state_r2_endpoint_url      = "endpoint-url"
      tenants_state_r2_secret_access_key = "secret-access-key"
    }
  }
}

override_resource {
  target          = random_bytes.tenants_state_encryption_key
  override_during = plan
  values = {
    base64 = "encryption-key"
  }
}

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

run "nobody_rewrites_the_branch_that_argo_cd_follows" {
  command = plan

  assert {
    condition     = jsonencode({ for name, repository in module.repository : name => repository.generated_branches if length(repository.generated_branches) > 0 }) == jsonencode({ "gitops-tenants" = ["refs/heads/clusters"] })
    error_message = "The branch clusters of gitops-tenants must keep its history."
  }
}

run "each_environment_has_the_secrets_that_its_job_reads" {
  command = plan

  assert {
    condition = jsonencode({ for name, repository in module.repository : name => repository.environment_secrets if length(repository.environment_secrets) > 0 }) == jsonencode({
      "gitops-tenants" = { cloudflare = ["CLOUDFLARE_ACCOUNT_ID", "CLOUDFLARE_API_TOKEN", "STATE_ACCESS_KEY_ID", "STATE_ENCRYPTION_KEY", "STATE_ENDPOINT_URL", "STATE_SECRET_ACCESS_KEY"] }
    })
    error_message = "The job of gitops-tenants reads these secrets."
  }
}

run "each_secret_has_the_value_of_its_output" {
  command = plan

  assert {
    condition = nonsensitive(jsonencode(local.environments)) == jsonencode({
      "gitops-tenants" = {
        cloudflare = {
          CLOUDFLARE_ACCOUNT_ID   = "account-id"
          CLOUDFLARE_API_TOKEN    = "api-token"
          STATE_ACCESS_KEY_ID     = "access-key-id"
          STATE_ENCRYPTION_KEY    = "encryption-key"
          STATE_ENDPOINT_URL      = "endpoint-url"
          STATE_SECRET_ACCESS_KEY = "secret-access-key"
        }
      }
    })
    error_message = "A secret must hold the value that it is named after."
  }
}
