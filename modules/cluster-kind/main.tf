resource "kind_cluster" "this" {
  name            = var.name
  node_image      = var.node_image
  kubeconfig_path = var.kubeconfig_path
  wait_for_ready  = local.nodes_get_ready_without_a_cni_from_the_bootstrap

  kind_config {
    kind        = "Cluster"
    api_version = "kind.x-k8s.io/v1alpha4"

    node {
      role = "control-plane"
    }

    networking {
      disable_default_cni = var.disable_default_cni
      kube_proxy_mode     = var.disable_default_cni ? "none" : "iptables"
    }
  }
}
