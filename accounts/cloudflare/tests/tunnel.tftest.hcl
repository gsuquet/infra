mock_provider "cloudflare" {}

override_resource {
  target          = cloudflare_zero_trust_tunnel_cloudflared.this
  override_during = plan
  values = {
    id = "6ff42ae2-765d-4adf-8112-31c55c1551ef"
  }
}

override_resource {
  target          = module.domain["gsuquet.com"].cloudflare_zone.this
  override_during = plan
  values = {
    id = "zone-gsuquet-com"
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
  tunnel_routes = {
    "home.gsuquet.com"  = { service = "http://home-assistant.home-assistant.svc.cluster.local:8123" }
    "files.gsuquet.com" = { service = "https://files.files.svc.cluster.local:443" }
  }
}

run "the_tunnel_is_managed_from_cloudflare" {
  command = plan

  assert {
    condition     = cloudflare_zero_trust_tunnel_cloudflared.this.config_src == "cloudflare"
    error_message = "The tunnel must take its configuration from Cloudflare, so cloudflared needs only the token."
  }

  assert {
    condition     = cloudflare_zero_trust_tunnel_cloudflared.this.name == "talos-hom-01"
    error_message = "The tunnel must be named after the home cluster by default."
  }

  assert {
    condition     = cloudflare_zero_trust_tunnel_cloudflared.this.tunnel_secret == null
    error_message = "The tunnel must not set a secret, which would be stored in state."
  }
}

run "the_ingress_routes_each_hostname_then_refuses_the_rest" {
  command = plan

  assert {
    condition     = cloudflare_zero_trust_tunnel_cloudflared_config.this.tunnel_id == "6ff42ae2-765d-4adf-8112-31c55c1551ef"
    error_message = "The configuration must belong to the tunnel."
  }

  assert {
    condition = [for r in cloudflare_zero_trust_tunnel_cloudflared_config.this.config.ingress : "${coalesce(r.hostname, "*")} ${r.service}"] == [
      "files.gsuquet.com https://files.files.svc.cluster.local:443",
      "home.gsuquet.com http://home-assistant.home-assistant.svc.cluster.local:8123",
      "* http://cilium-gateway-gateway.gateway.svc.cluster.local:80",
    ]
    error_message = "The ingress must hold one rule per route, then one that sends the rest to the Gateway of the tenants."
  }
}

run "each_route_is_a_proxied_cname_to_the_tunnel" {
  command = plan

  assert {
    condition     = toset(keys(cloudflare_dns_record.tunnel_route)) == toset(["home.gsuquet.com", "files.gsuquet.com"])
    error_message = "There must be one DNS record per route."
  }

  assert {
    condition = alltrue([for r in values(cloudflare_dns_record.tunnel_route) :
      r.type == "CNAME" && r.proxied && r.ttl == 1 && r.zone_id == "zone-gsuquet-com"
      && r.content == "6ff42ae2-765d-4adf-8112-31c55c1551ef.cfargotunnel.com"
    ])
    error_message = "Each record must be a proxied CNAME, in the zone of its domain, to <tunnel id>.cfargotunnel.com."
  }
}

run "no_route_means_only_the_catch_all" {
  command = plan

  variables {
    tunnel_routes = {}
  }

  assert {
    condition     = length(cloudflare_zero_trust_tunnel_cloudflared_config.this.config.ingress) == 1
    error_message = "Without routes the ingress must hold the catch-all only."
  }

  assert {
    condition     = length(cloudflare_dns_record.tunnel_route) == 0
    error_message = "Without routes there must be no DNS record."
  }
}

run "a_service_outside_the_cluster_is_refused" {
  command = plan

  variables {
    tunnel_routes = {
      "home.gsuquet.com" = { service = "http://192.168.1.10:8123" }
    }
  }

  expect_failures = [var.tunnel_routes]
}

run "a_hostname_outside_the_domains_is_refused" {
  command = plan

  variables {
    tunnel_routes = {
      "home.example.org" = { service = "http://home-assistant.home-assistant.svc.cluster.local:8123" }
    }
  }

  expect_failures = [var.tunnel_routes]
}
