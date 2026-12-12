variable "node" {
  description = "IPv4 address that the router's DHCP reservation gives olympus. Set in the gitignored local.auto.tfvars"
  type        = string
  nullable    = false
}
