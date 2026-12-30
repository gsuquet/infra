variable "account_id" {
  description = "Cloudflare account identifier (set via TF_VAR_account_id)"
  type        = string
  sensitive   = true
  nullable    = false
}

variable "domains" {
  description = "Domains managed in this account, keyed by apex domain name"
  type = map(object({
    zone_settings = optional(map(string), {})
    caa_issuers   = optional(list(string), ["letsencrypt.org"])
    hsts_max_age  = optional(number, 31536000)
    proton = optional(object({
      verification = string
      dkim_target  = string
      dmarc        = optional(string, "v=DMARC1; p=quarantine")
    }))
  }))
  default = {
    "gsuquet.com" = {
      hsts_max_age = 86400
      proton = {
        verification = "454bd6dc87d5f8902d743764672696a158aff8cf"
        dkim_target  = "dreoysz2xi4pom4tvksmruysugk2khqrsns6in2gqsgq357nzl3ea"
      }
    }
  }
}

variable "zero_trust_team_name" {
  description = "Zero Trust team name, chosen at onboarding; the team domain is <name>.cloudflareaccess.com"
  type        = string
  default     = "gsuquet"
}

variable "access_groups" {
  description = "Access groups keyed by name: member emails, and groups whose members they include (one level). Set in the gitignored local.auto.tfvars"
  type = map(object({
    emails   = optional(list(string), [])
    includes = optional(list(string), [])
  }))
  nullable = false

  validation {
    condition = alltrue([
      for g in ["owner", "household", "family"] : length(try(var.access_groups[g].emails, [])) + length(try(var.access_groups[g].includes, [])) > 0
    ])
    error_message = "Groups owner, household and family are used by the reusable policies and need members."
  }

  validation {
    condition     = alltrue(flatten([for g in values(var.access_groups) : [for i in g.includes : contains(keys(var.access_groups), i)]]))
    error_message = "Every included group must be a key of access_groups."
  }
}

variable "github_identity_provider_id" {
  description = "ID of the GitHub identity provider created in the dashboard, accepted as a strong login; null until it exists"
  type        = string
  default     = null
}

variable "access_strong_login_enforced" {
  description = "Require a passkey or GitHub login on sensitive policies; enable once every member has enrolled a passkey"
  type        = bool
  default     = true
  nullable    = false
}

variable "state_bucket_name" {
  description = "Name of the R2 bucket storing Terraform states; must match the bucket in backend.tf"
  type        = string
  default     = "terraform-state"
  nullable    = false
}

variable "state_bucket_location" {
  description = "Location hint of the state bucket, only honored at creation"
  type        = string
  default     = "weur"
  nullable    = false

  validation {
    condition     = contains(["apac", "eeur", "enam", "weur", "wnam", "oc"], var.state_bucket_location)
    error_message = "Must be one of apac, eeur, enam, weur, wnam, oc."
  }
}

variable "account_name" {
  description = "Display name of the Cloudflare account"
  type        = string
  default     = "gsuquet"
  nullable    = false
}

variable "notification_emails" {
  description = "Recipients of account notifications. Set in the gitignored local.auto.tfvars"
  type        = list(string)
  nullable    = false

  validation {
    condition     = length(var.notification_emails) > 0
    error_message = "At least one recipient is needed."
  }
}

variable "volsync_bucket_name" {
  description = "Name of the R2 bucket VolSync backs volumes up to, separate from the state bucket"
  type        = string
  default     = "volsync"
  nullable    = false

  validation {
    condition     = var.volsync_bucket_name != var.state_bucket_name
    error_message = "Must differ from state_bucket_name: the VolSync token must not reach the Terraform states."
  }
}

variable "volsync_bucket_location" {
  description = "Location hint of the VolSync bucket, only honored at creation"
  type        = string
  default     = "weur"
  nullable    = false

  validation {
    condition     = contains(["apac", "eeur", "enam", "weur", "wnam", "oc"], var.volsync_bucket_location)
    error_message = "Must be one of apac, eeur, enam, weur, wnam, oc."
  }
}

variable "tenants_state_bucket_name" {
  description = "Name of the R2 bucket storing the Terraform state of gitops-tenants; must match the bucket in its cloudflare/backend.tf"
  type        = string
  default     = "terraform-state-tenants"
  nullable    = false

  validation {
    condition     = !contains([var.state_bucket_name, var.volsync_bucket_name], var.tenants_state_bucket_name)
    error_message = "Must differ from state_bucket_name and volsync_bucket_name: the token of gitops-tenants must reach neither."
  }
}

variable "checked_deployments" {
  description = "Components of gitops-tenants whose deployment looks at the component behind its sign-in, each with a service token of its own"
  type        = set(string)
  default     = ["atrium"]
  nullable    = false

  validation {
    condition     = alltrue([for name in var.checked_deployments : can(regex("^[a-z0-9]([a-z0-9-]*[a-z0-9])?$", name))])
    error_message = "Each must be the name of a component: lowercase letters, digits and hyphens."
  }
}

variable "tunnel_name" {
  description = "Name of the Cloudflare Tunnel that the cloudflared component of the home cluster runs"
  type        = string
  default     = "talos-hom-01"
  nullable    = false
}

variable "tunnel_routes" {
  description = "Public hostnames of the tunnel, each under a key of domains, and the ClusterIP Service each one reaches"
  type = map(object({
    service = string
  }))
  default  = {}
  nullable = false

  validation {
    condition = alltrue([
      for r in values(var.tunnel_routes) : can(regex("^https?://[a-z0-9]([-a-z0-9]*[a-z0-9])?\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?\\.svc\\.cluster\\.local:[0-9]+$", r.service))
    ])
    error_message = "Each service must be http(s)://<service>.<namespace>.svc.cluster.local:<port>."
  }

  validation {
    condition = alltrue([
      for h in keys(var.tunnel_routes) : length([for d in keys(var.domains) : d if endswith(h, ".${d}")]) == 1
    ])
    error_message = "Each hostname must be a subdomain of exactly one key of domains."
  }
}
