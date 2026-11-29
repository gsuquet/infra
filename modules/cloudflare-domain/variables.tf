variable "account_id" {
  description = "Cloudflare account identifier owning the zone"
  type        = string
  sensitive   = true
  nullable    = false
}

variable "domain" {
  description = "Apex domain name of the zone"
  type        = string
  nullable    = false
}

variable "zone_settings" {
  description = "Zone settings overriding the baseline, keyed by setting ID (e.g. ssl = \"full\")"
  type        = map(string)
  default     = {}
  nullable    = false
}

variable "caa_issuers" {
  description = "Certificate authorities allowed to issue for the zone, besides Cloudflare's own CAs; empty disables CAA records"
  type        = list(string)
  default     = ["letsencrypt.org"]
  nullable    = false
}

variable "proton" {
  description = "Proton Mail settings for this domain: verification is the value after protonmail-verification=, dkim_target the per-domain hash in the DKIM CNAME targets; null disables mail records"
  type = object({
    verification = string
    dkim_target  = string
    dmarc        = string
  })
  default = null
}

variable "hsts_max_age" {
  description = "HSTS max-age in seconds; raise it gradually (1 day, 1 month, 1 year) since browsers cache it"
  type        = number
  default     = 31536000
  nullable    = false
}
