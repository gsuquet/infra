variable "name" {
  description = "Cluster name, equal to the cluster root folder clusters/<name>/"
  type        = string
  nullable    = false

  validation {
    condition     = can(regex("^talos-[a-z0-9]{2,6}-[0-9]{2}$", var.name))
    error_message = "A Talos cluster is named talos-<location>-<nn>, for example talos-hom-01."
  }
}

variable "node" {
  description = "IPv4 address of the single node, control plane that also runs workloads; it keeps it through a DHCP reservation"
  type        = string
  nullable    = false

  validation {
    condition     = can(regex("^(25[0-5]|2[0-4][0-9]|1[0-9]{2}|[1-9]?[0-9])(\\.(25[0-5]|2[0-4][0-9]|1[0-9]{2}|[1-9]?[0-9])){3}$", var.node))
    error_message = "node is an IPv4 address, for example 192.168.1.10."
  }
}

variable "hostname" {
  description = "Static hostname of the node"
  type        = string
  nullable    = false

  validation {
    condition     = can(regex("^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$", var.hostname))
    error_message = "hostname is one DNS label: lowercase letters, digits and '-'."
  }
}

variable "talos_version" {
  description = "Talos version v<x.y.z> of the installer image and of the machine configuration contract; changing it on a running node is an upgrade, which this module does not handle"
  type        = string
  nullable    = false

  validation {
    condition     = can(regex("^v[0-9]+\\.[0-9]+\\.[0-9]+$", var.talos_version))
    error_message = "talos_version is v<x.y.z>, for example v1.14.8."
  }
}

variable "kubernetes_version" {
  description = "Kubernetes version <x.y.z> the node starts with, equal to kubernetesVersion of the cluster file"
  type        = string
  nullable    = false

  validation {
    condition     = can(regex("^[0-9]+\\.[0-9]+\\.[0-9]+$", var.kubernetes_version))
    error_message = "kubernetes_version is <x.y.z>, for example 1.37.0."
  }
}

variable "overlay" {
  description = "Image Factory overlay of a single-board computer, for example siderolabs/sbc-raspberrypi with rpi_generic; null for a machine that needs none"
  type = object({
    image = string
    name  = string
  })
  default = null
}

variable "install_disk" {
  description = "System disk Talos is installed to and boots from"
  type        = string
  default     = "/dev/sda"
  nullable    = false
}

variable "ephemeral_max_size" {
  description = "Largest size of the EPHEMERAL volume (images, logs, emptyDir) on the system disk; the rest of the disk goes to the local-path-provisioner volume. Applied only when the volume is first provisioned"
  type        = string
  default     = "64GiB"
  nullable    = false
}

variable "local_path_min_size" {
  description = "Smallest size of the local-path-provisioner volume, which grows over the free space of the system disk. Applied only when the volume is first provisioned"
  type        = string
  default     = "20GiB"
  nullable    = false
}

variable "kubeconfig_path" {
  description = "File the admin kubeconfig of the cluster is written to; never committed"
  type        = string
  nullable    = false
}

variable "talosconfig_path" {
  description = "File the talosctl client configuration of the cluster is written to; never committed"
  type        = string
  nullable    = false
}

variable "architecture" {
  description = "CPU architecture of the node, for the Image Factory disk image"
  type        = string
  default     = "amd64"
  nullable    = false

  validation {
    condition     = contains(["amd64", "arm64"], var.architecture)
    error_message = "architecture is amd64 or arm64."
  }
}
