variable "name" {
  description = "Cluster name, equal to the cluster root folder clusters/<name>/, which also holds its cluster.yaml"
  type        = string
  nullable    = false

  validation {
    condition     = can(regex("^kind-[a-z0-9]{2,6}-[0-9]{2}$", var.name))
    error_message = "A kind cluster is named kind-<location>-<nn>, for example kind-loc-01."
  }
}

variable "kubeconfig_path" {
  description = "File the kubeconfig of the cluster is written to; Terraform never writes ~/.kube/config, cluster:kubeconfig merges this file into it"
  type        = string
  nullable    = false
}

variable "node_image" {
  description = "kindest/node:v<x.y.z> image; null keeps the default of the provider's kind version. A cluster root sets it to v + kubernetesVersion of its cluster.yaml, which schemas:check enforces"
  type        = string
  default     = null
}

variable "disable_default_cni" {
  description = "Start without kindnet and kube-proxy, for a cluster whose bootstrap installs Cilium"
  type        = bool
  default     = false
  nullable    = false
}

variable "workers" {
  description = "Number of worker nodes beside the control plane; 0 schedules every pod on the control plane, at least 2 let cluster:check drain one"
  type        = number
  default     = 0
  nullable    = false

  validation {
    condition     = var.workers >= 0 && floor(var.workers) == var.workers
    error_message = "workers is a whole number of at least 0."
  }
}
