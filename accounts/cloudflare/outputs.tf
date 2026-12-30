output "state_r2_bucket_name" {
  description = "Name of the R2 bucket storing Terraform states"
  value       = cloudflare_r2_bucket.state.name
}

output "zero_trust_access_policy_ids" {
  description = "IDs of the reusable Access policies, keyed by name, referenced by tenant Access applications"
  value = merge(
    { for name, p in cloudflare_zero_trust_access_policy.this : name => p.id },
    { (cloudflare_zero_trust_access_policy.internet_open.name) = cloudflare_zero_trust_access_policy.internet_open.id },
    { for p in cloudflare_zero_trust_access_policy.deployment : p.name => p.id },
  )
}

output "deployment_client_ids" {
  description = "Client IDs of the service tokens that let the check of a deployment through the sign-in, keyed by component"
  value       = { for name, token in cloudflare_zero_trust_access_service_token.deployment : name => token.client_id }
  sensitive   = true
}

output "deployment_client_secrets" {
  description = "Client secrets of the service tokens that let the check of a deployment through the sign-in, keyed by component"
  value       = { for name, token in cloudflare_zero_trust_access_service_token.deployment : name => token.client_secret }
  sensitive   = true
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

output "tenants_state_r2_endpoint_url" {
  description = "S3 endpoint of R2 for the Terraform state of gitops-tenants"
  value       = "https://${var.account_id}.r2.cloudflarestorage.com"
  sensitive   = true
}

output "tenants_state_r2_access_key_id" {
  description = "S3 access key ID of the token for the state of gitops-tenants: the token ID"
  value       = cloudflare_account_token.tenants_state.id
  sensitive   = true
}

output "tenants_state_r2_secret_access_key" {
  description = "S3 secret access key of the token for the state of gitops-tenants: the SHA-256 of the token value"
  value       = sha256(cloudflare_account_token.tenants_state.value)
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
