mock_provider "github" {}

override_data {
  target = data.terraform_remote_state.cloudflare
  values = {
    outputs = {
      account_id                         = "account-id"
      deployment_client_ids              = { atrium = "client-id" }
      deployment_client_secrets          = { atrium = "client-secret" }
      tenants_api_token                  = "api-token"
      tenants_state_r2_access_key_id     = "access-key-id"
      tenants_state_r2_endpoint_url      = "endpoint-url"
      tenants_state_r2_secret_access_key = "secret-access-key"
    }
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

run "each_environment_has_the_secrets_that_its_job_reads" {
  command = plan

  assert {
    condition = jsonencode({ for name, repository in module.repository : name => repository.environment_secrets if length(repository.environment_secrets) > 0 }) == jsonencode({
      "atrium"         = { production = ["ACCESS_CLIENT_ID", "ACCESS_CLIENT_SECRET"] }
      "gitops-tenants" = { cloudflare = ["CLOUDFLARE_ACCOUNT_ID", "CLOUDFLARE_API_TOKEN", "STATE_ACCESS_KEY_ID", "STATE_ENDPOINT_URL", "STATE_SECRET_ACCESS_KEY"] }
    })
    error_message = "The jobs of atrium and gitops-tenants read these secrets."
  }
}

run "each_secret_has_the_value_of_its_output" {
  command = plan

  assert {
    condition = nonsensitive(jsonencode(local.environments)) == jsonencode({
      "atrium" = {
        production = {
          ACCESS_CLIENT_ID     = "client-id"
          ACCESS_CLIENT_SECRET = "client-secret"
        }
      }
      "gitops-tenants" = {
        cloudflare = {
          CLOUDFLARE_ACCOUNT_ID   = "account-id"
          CLOUDFLARE_API_TOKEN    = "api-token"
          STATE_ACCESS_KEY_ID     = "access-key-id"
          STATE_ENDPOINT_URL      = "endpoint-url"
          STATE_SECRET_ACCESS_KEY = "secret-access-key"
        }
      }
    })
    error_message = "A secret must hold the output of accounts/cloudflare that it is named after."
  }
}
