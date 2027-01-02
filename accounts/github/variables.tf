variable "owner" {
  description = "GitHub account that owns the repositories"
  type        = string
  default     = "gsuquet"
  nullable    = false
}

variable "state_encryption_key" {
  description = "Key that encrypts the states and plans of this repository (set via TF_VAR_state_encryption_key)"
  type        = string
  sensitive   = true
  nullable    = false
}
