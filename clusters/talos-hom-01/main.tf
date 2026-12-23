module "cluster" {
  source = "../../modules/talos-cluster"

  name               = local.name
  node               = var.node
  hostname           = "olympus"
  talos_version      = "v1.14.8"
  kubernetes_version = "1.37.0"
  architecture       = "arm64"
  install_disk       = "/dev/sda"
  overlay = {
    image = "siderolabs/sbc-raspberrypi"
    name  = "rpi_generic"
  }
  kubeconfig_path  = "${path.module}/kubeconfig"
  talosconfig_path = "${path.module}/talosconfig"
}
