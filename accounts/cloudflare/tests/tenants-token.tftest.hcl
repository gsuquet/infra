mock_provider "cloudflare" {}

override_module {
  target          = module.domain
  override_during = plan
  outputs = {
    zone_id           = "zone-id"
    zone_name_servers = []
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

run "the_token_changes_workers_databases_sign_ins_and_tokens_of_this_account_only" {
  command = plan

  assert {
    condition = toset([for g in cloudflare_account_token.tenants.policies[0].permission_groups : g.id]) == toset([
      "09b2857d1c31407795e75e3fed8617a1",
      "1e13c5124ca64b72b1969a67e8829049",
      "5bc3f8b21c554832afc660159ab75fa4",
      "a1c0fec57cf94af79479a6d827fa518c",
      "e086da7e2179491d91ee5f35b3ca210a",
      "efea2ab8357b47888938f101ae5e053f",
    ])
    error_message = "The token must hold D1 Write, Access: Apps and Policies Write, Access: Service Tokens Write, Account API Tokens Write, Cloudflare Tunnel Read and Workers Scripts Write only."
  }

  assert {
    condition = jsondecode(nonsensitive(cloudflare_account_token.tenants.policies[0].resources)) == {
      "com.cloudflare.api.account.0123456789abcdef0123456789abcdef" = "*"
    }
    error_message = "The token must name this account as its only account."
  }
}

run "the_token_only_changes_the_names_in_the_zones_of_this_configuration" {
  command = plan

  assert {
    condition     = length(cloudflare_account_token.tenants.policies) == 2 && [for policy in cloudflare_account_token.tenants.policies : policy.effect] == ["allow", "allow"]
    error_message = "The token must have one policy for the account and one for the zones."
  }

  assert {
    condition     = [for g in cloudflare_account_token.tenants.policies[1].permission_groups : g.id] == ["4755a26eedb94da69e1066d98aa820be", "c8fed203ed3043cba015a93ad1616f1f"]
    error_message = "The token must hold DNS Write and Zone Read only on the zones."
  }

  assert {
    condition = jsondecode(cloudflare_account_token.tenants.policies[1].resources) == {
      "com.cloudflare.api.account.zone.zone-id" = "*"
    }
    error_message = "The token must name each zone, not every zone."
  }
}

run "the_token_and_the_account_are_sensitive_outputs" {
  command = plan

  assert {
    condition     = issensitive(output.tenants_api_token) && issensitive(output.account_id)
    error_message = "Neither the token nor the account ID may show in a plan."
  }
}
