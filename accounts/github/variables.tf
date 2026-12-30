variable "owner" {
  description = "GitHub account that owns the repositories"
  type        = string
  default     = "gsuquet"
  nullable    = false
}

variable "tenants_state_access_key_id" {
  description = "S3 access key ID of the token that reads and writes the state of gitops-tenants alone (set via TF_VAR_tenants_state_access_key_id)"
  type        = string
  nullable    = false
  sensitive   = true
}

variable "tenants_state_endpoint_url" {
  description = "S3 endpoint of the Cloudflare account that keeps the states (set via TF_VAR_tenants_state_endpoint_url)"
  type        = string
  nullable    = false
  sensitive   = true
}

variable "tenants_state_secret_access_key" {
  description = "S3 secret access key of the token that reads and writes the state of gitops-tenants alone (set via TF_VAR_tenants_state_secret_access_key)"
  type        = string
  nullable    = false
  sensitive   = true
}
