variable "node" {
  description = "IPv4 address that the router's DHCP reservation gives olympus. Set in the gitignored local.auto.tfvars"
  type        = string
  nullable    = false
}

variable "state_encryption_key" {
  description = "Key that encrypts the states and plans of this repository (set via TF_VAR_state_encryption_key)"
  type        = string
  sensitive   = true
  nullable    = false
}
