mock_provider "cloudflare" {}

override_resource {
  target          = cloudflare_zero_trust_access_policy.internet_open
  override_during = plan
  values          = { id = "internet-open-id" }
}

override_resource {
  target          = cloudflare_zero_trust_access_policy.this
  override_during = plan
  values          = { id = "sign-in-id" }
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

run "internet_open_lets_everyone_in_without_a_sign_in" {
  command = plan

  assert {
    condition     = cloudflare_zero_trust_access_policy.internet_open.decision == "bypass" && [for rule in cloudflare_zero_trust_access_policy.internet_open.include : rule.everyone != null] == [true]
    error_message = "internet-open must bypass the sign-in for everyone."
  }

  assert {
    condition     = sort(keys(output.zero_trust_access_policy_ids)) == tolist(["family-sensitive", "household-standard", "internet-open", "owner-sensitive"])
    error_message = "The output must name every reusable policy."
  }
}

run "no_other_policy_skips_the_sign_in" {
  command = plan

  assert {
    condition     = alltrue([for policy in cloudflare_zero_trust_access_policy.this : policy.decision == "allow"])
    error_message = "Only internet-open may bypass the sign-in."
  }
}

run "no_account_wide_application_skips_the_sign_in" {
  command = plan

  assert {
    condition = alltrue([
      for application in concat(values(cloudflare_zero_trust_access_application.catch_all), [
        cloudflare_zero_trust_access_application.app_launcher,
        cloudflare_zero_trust_access_application.warp,
      ]) : [for policy in application.policies : policy.id] == ["sign-in-id"]
    ])
    error_message = "The catch-all, the App Launcher and WARP must ask for a sign-in."
  }
}
