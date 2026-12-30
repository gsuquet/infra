mock_provider "cloudflare" {}

override_data {
  target = data.cloudflare_zero_trust_tunnel_cloudflared_token.this
  values = {
    token = "tunnel-token"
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

run "the_token_output_is_the_token_of_the_tunnel" {
  command = apply

  assert {
    condition     = data.cloudflare_zero_trust_tunnel_cloudflared_token.this.tunnel_id == cloudflare_zero_trust_tunnel_cloudflared.this.id
    error_message = "The token must be read for the tunnel."
  }

  assert {
    condition     = nonsensitive(output.tunnel_token) == "tunnel-token"
    error_message = "The tunnel_token output must be the token of the tunnel."
  }

  assert {
    condition     = output.tunnel_id == cloudflare_zero_trust_tunnel_cloudflared.this.id
    error_message = "The tunnel_id output must be the ID of the tunnel."
  }
}
