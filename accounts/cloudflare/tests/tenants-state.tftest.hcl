mock_provider "cloudflare" {}

override_resource {
  target          = cloudflare_account_token.tenants_state
  override_during = plan
  values = {
    id    = "token-id"
    value = "token-value"
  }
}

variables {
  account_id          = "0123456789abcdef0123456789abcdef"
  notification_emails = ["owner@example.com"]
  access_groups = {
    owner     = { emails = ["owner@example.com"] }
    household = { emails = ["member@example.com"] }
    family    = { includes = ["household"] }
  }
}

run "the_state_of_the_tenants_has_a_bucket_of_its_own" {
  command = plan

  assert {
    condition     = cloudflare_r2_bucket.tenants_state.name == "terraform-state-tenants"
    error_message = "The bucket must have the name that the backend of gitops-tenants uses."
  }
}

run "the_token_reads_and_writes_objects_of_that_bucket_only" {
  command = plan

  assert {
    condition     = [for policy in cloudflare_account_token.tenants_state.policies : policy.effect] == ["allow"]
    error_message = "The token must have exactly one policy, which allows."
  }

  assert {
    condition     = [for g in cloudflare_account_token.tenants_state.policies[0].permission_groups : g.id] == ["2efd5506f9c8494dacb1fa10a3e7d5b6"]
    error_message = "The token must hold Workers R2 Storage Bucket Item Write only."
  }

  assert {
    condition = jsondecode(nonsensitive(cloudflare_account_token.tenants_state.policies[0].resources)) == {
      "com.cloudflare.edge.r2.bucket.0123456789abcdef0123456789abcdef_default_terraform-state-tenants" = "*"
    }
    error_message = "The token must name the bucket of gitops-tenants as its only resource."
  }
}

run "the_bucket_cannot_be_the_state_bucket" {
  command = plan

  variables {
    tenants_state_bucket_name = "terraform-state"
  }

  expect_failures = [var.tenants_state_bucket_name]
}

run "the_bucket_cannot_be_the_volsync_bucket" {
  command = plan

  variables {
    tenants_state_bucket_name = "volsync"
  }

  expect_failures = [var.tenants_state_bucket_name]
}

run "the_s3_credentials_are_sensitive_outputs" {
  command = plan

  assert {
    condition = alltrue([
      issensitive(output.tenants_state_r2_endpoint_url),
      issensitive(output.tenants_state_r2_access_key_id),
      issensitive(output.tenants_state_r2_secret_access_key),
    ])
    error_message = "Every output of the token must be sensitive."
  }

  assert {
    condition     = nonsensitive(output.tenants_state_r2_access_key_id) == "token-id" && nonsensitive(output.tenants_state_r2_secret_access_key) == sha256("token-value")
    error_message = "The access key must be the token ID, and the secret the SHA-256 of the token value."
  }
}
