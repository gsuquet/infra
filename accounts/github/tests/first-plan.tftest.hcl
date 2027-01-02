mock_provider "github" {}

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

variables {
  is_test = true
}

run "the_environments_are_known_before_the_encryption_key_exists" {
  command = plan

  assert {
    condition     = keys(module.repository["gitops-tenants"].environment_secrets) == ["cloudflare"]
    error_message = "The first plan must name each environment while the key is still to be made."
  }
}
