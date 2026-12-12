module "cluster" {
  source = "../../modules/kind-cluster"

  name                = local.name
  kubeconfig_path     = "${path.module}/kubeconfig"
  disable_default_cni = true
  workers             = 2
  node_image          = "kindest/node:v1.37.0@sha256:a1ed56cfb0e7b93589bdf97c8cd566405a265939e3620fc4f5de89adff580ae5"
}
