output "state_r2_bucket_name" {
  description = "Name of the R2 bucket storing Terraform states"
  value       = cloudflare_r2_bucket.state.name
}

output "zero_trust_access_policy_ids" {
  description = "IDs of the reusable Access policies, keyed by name, referenced by tenant Access applications"
  value       = { for name, p in cloudflare_zero_trust_access_policy.this : name => p.id }
}

output "zero_trust_organization_auth_domain" {
  description = "Zero Trust team domain"
  value       = cloudflare_zero_trust_organization.this.auth_domain
}

output "zone_name_servers" {
  description = "Cloudflare nameservers to set at each domain's registrar, keyed by domain"
  value       = { for d, m in module.domain : d => m.zone_name_servers }
}

output "volsync_r2_endpoint_url" {
  description = "S3 endpoint of R2 for VolSync's restic repository"
  value       = "https://${var.account_id}.r2.cloudflarestorage.com"
  sensitive   = true
}

output "volsync_r2_bucket_name" {
  description = "Name of the R2 bucket VolSync backs volumes up to"
  value       = cloudflare_r2_bucket.volsync.name
  sensitive   = true
}

output "volsync_r2_access_key_id" {
  description = "S3 access key ID of the VolSync token: the token ID"
  value       = cloudflare_account_token.volsync.id
  sensitive   = true
}

output "volsync_r2_secret_access_key" {
  description = "S3 secret access key of the VolSync token: the SHA-256 of the token value"
  value       = sha256(cloudflare_account_token.volsync.value)
  sensitive   = true
}

output "tunnel_id" {
  description = "ID of the Cloudflare Tunnel"
  value       = cloudflare_zero_trust_tunnel_cloudflared.this.id
}

output "tunnel_token" {
  description = "Token that the cloudflared connector runs the tunnel with, for mise run cluster:secrets to seed as cloudflared-tunnel"
  value       = data.cloudflare_zero_trust_tunnel_cloudflared_token.this.token
  sensitive   = true
}
