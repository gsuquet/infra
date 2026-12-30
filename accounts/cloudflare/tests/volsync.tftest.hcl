mock_provider "cloudflare" {}

override_resource {
  target          = cloudflare_account_token.volsync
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

run "the_volsync_bucket_is_a_bucket_of_its_own" {
  command = plan

  assert {
    condition     = cloudflare_r2_bucket.volsync.name == "volsync"
    error_message = "The VolSync bucket must be named volsync."
  }

  assert {
    condition     = cloudflare_r2_bucket.volsync.name != cloudflare_r2_bucket.state.name
    error_message = "The VolSync bucket must not be the state bucket."
  }

  assert {
    condition     = cloudflare_r2_bucket.volsync.jurisdiction == "default"
    error_message = "The VolSync bucket must stay in the default jurisdiction, which its token resource names."
  }
}

run "the_token_reads_and_writes_objects_of_the_volsync_bucket_only" {
  command = plan

  assert {
    condition     = length(cloudflare_account_token.volsync.policies) == 1
    error_message = "The token must have exactly one policy."
  }

  assert {
    condition     = cloudflare_account_token.volsync.policies[0].effect == "allow"
    error_message = "The token policy must allow."
  }

  assert {
    condition     = [for g in cloudflare_account_token.volsync.policies[0].permission_groups : g.id] == ["2efd5506f9c8494dacb1fa10a3e7d5b6"]
    error_message = "The token must hold Workers R2 Storage Bucket Item Write only."
  }

  assert {
    condition = jsondecode(nonsensitive(cloudflare_account_token.volsync.policies[0].resources)) == {
      "com.cloudflare.edge.r2.bucket.0123456789abcdef0123456789abcdef_default_volsync" = "*"
    }
    error_message = "The token must name the VolSync bucket as its only resource."
  }
}

run "the_token_follows_a_renamed_bucket" {
  command = plan

  variables {
    volsync_bucket_name = "backups"
  }

  assert {
    condition = jsondecode(nonsensitive(cloudflare_account_token.volsync.policies[0].resources)) == {
      "com.cloudflare.edge.r2.bucket.0123456789abcdef0123456789abcdef_default_backups" = "*"
    }
    error_message = "The token must name the renamed bucket as its only resource."
  }
}

run "the_volsync_bucket_cannot_be_the_state_bucket" {
  command = plan

  variables {
    volsync_bucket_name = "terraform-state"
  }

  expect_failures = [var.volsync_bucket_name]
}

run "the_s3_credentials_are_sensitive_outputs" {
  command = plan

  assert {
    condition = alltrue([
      issensitive(output.volsync_r2_endpoint_url),
      issensitive(output.volsync_r2_bucket_name),
      issensitive(output.volsync_r2_access_key_id),
      issensitive(output.volsync_r2_secret_access_key),
    ])
    error_message = "Every VolSync output must be sensitive."
  }

  assert {
    condition     = nonsensitive(output.volsync_r2_endpoint_url) == "https://0123456789abcdef0123456789abcdef.r2.cloudflarestorage.com"
    error_message = "The endpoint must be the account's R2 S3 endpoint."
  }

  assert {
    condition     = nonsensitive(output.volsync_r2_access_key_id) == "token-id"
    error_message = "The access key ID must be the token ID."
  }

  assert {
    condition     = nonsensitive(output.volsync_r2_secret_access_key) == sha256("token-value")
    error_message = "The secret access key must be the SHA-256 of the token value."
  }
}
