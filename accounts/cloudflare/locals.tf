locals {
  r2_permission_group_ids = {
    bucket_item_write = "2efd5506f9c8494dacb1fa10a3e7d5b6"
  }

  tenants_permission_group_ids = {
    account = {
      access_apps_and_policies_write = "1e13c5124ca64b72b1969a67e8829049"
      access_service_tokens_write    = "a1c0fec57cf94af79479a6d827fa518c" # betterleaks:allow
      account_api_tokens_write       = "5bc3f8b21c554832afc660159ab75fa4" # betterleaks:allow
      cloudflare_tunnel_read         = "efea2ab8357b47888938f101ae5e053f"
      d1_write                       = "09b2857d1c31407795e75e3fed8617a1"
      workers_scripts_write          = "e086da7e2179491d91ee5f35b3ca210a"
    }
    zone = {
      dns_write = "4755a26eedb94da69e1066d98aa820be"
      zone_read = "c8fed203ed3043cba015a93ad1616f1f"
    }
  }

  access_tiers = {
    standard  = { session_duration = "24h", strong_login = false }
    sensitive = { session_duration = "8h", strong_login = true }
  }

  access_policies = {
    "owner-sensitive"    = { tier = "sensitive", groups = ["owner"] }
    "household-standard" = { tier = "standard", groups = ["owner", "household"] }
    "family-sensitive"   = { tier = "sensitive", groups = ["owner", "family"] }
  }

  access_group_members = {
    for name, g in var.access_groups : name => distinct(concat(
      g.emails,
      flatten([for included in g.includes : var.access_groups[included].emails])
    ))
    if length(g.emails) + length(g.includes) > 0
  }

  notification_policies = {
    "abuse-report"  = { alert_type = "abuse_report_alert", description = "Cloudflare receives an abuse report about the account" }
    "tunnel-health" = { alert_type = "tunnel_health_event", description = "A Cloudflare Tunnel turns healthy, degraded or down" }
    "tunnel-update" = { alert_type = "tunnel_update_event", description = "A Cloudflare Tunnel is created or deleted" }
    "universal-ssl" = { alert_type = "universal_ssl_event_type", description = "A Universal SSL certificate is validated, issued, renewed or expires" }
  }

  strong_login_identity_provider_ids = compact([
    cloudflare_zero_trust_access_identity_provider.passkeys.id,
    var.github_identity_provider_id,
  ])
}
