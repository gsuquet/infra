locals {
  endpoint        = "https://${var.node}:6443"
  factory         = "factory.talos.dev"
  installer_image = "${local.factory}/metal-installer/${talos_image_factory_schematic.this.id}:${var.talos_version}"
  disk_image_url  = "https://${local.factory}/image/${talos_image_factory_schematic.this.id}/${var.talos_version}/metal-${var.architecture}.raw.xz"
  local_path_name = "local-path-provisioner"
  kubeprism_port  = 7445

  schematic = var.overlay == null ? { customization = {} } : {
    overlay = {
      image = var.overlay.image
      name  = var.overlay.name
    }
  }

  config_patches = [
    yamlencode({
      apiVersion = "v1alpha1"
      kind       = "UnattendedInstallConfig"
      installer = {
        image = local.installer_image
      }
      provisioning = {
        diskSelector = {
          match = "disk.dev_path == \"${var.install_disk}\""
        }
        wipe = false
      }
    }),
    yamlencode({
      apiVersion = "v1alpha1"
      kind       = "HostnameConfig"
      "$patch"   = "delete"
    }),
    yamlencode({
      apiVersion = "v1alpha1"
      kind       = "HostnameConfig"
      hostname   = var.hostname
    }),
    yamlencode({
      apiVersion = "v1alpha1"
      kind       = "DiscoveryServiceConfig"
      name       = "default"
      "$patch"   = "delete"
    }),
    yamlencode({
      apiVersion = "v1alpha1"
      kind       = "KubeFlannelCNIConfig"
      "$patch"   = "delete"
    }),
    yamlencode({
      apiVersion = "v1alpha1"
      kind       = "KubeProxyConfig"
      enabled    = false
    }),
    yamlencode({
      apiVersion = "v1alpha1"
      kind       = "KubePrismConfig"
      port       = local.kubeprism_port
    }),
    yamlencode({
      apiVersion = "v1alpha1"
      kind       = "KubeNodeConfig"
      "$patch"   = "delete"
    }),
    yamlencode({
      apiVersion = "v1alpha1"
      kind       = "KubeNodeConfig"
      labels = {
        "node-role.kubernetes.io/control-plane"                   = ""
        "node.kubernetes.io/exclude-from-external-load-balancers" = ""
      }
    }),
    yamlencode({
      apiVersion = "v1alpha1"
      kind       = "VolumeConfig"
      name       = "EPHEMERAL"
      provisioning = {
        maxSize = var.ephemeral_max_size
      }
    }),
    yamlencode({
      apiVersion = "v1alpha1"
      kind       = "UserVolumeConfig"
      name       = local.local_path_name
      volumeType = "partition"
      provisioning = {
        diskSelector = {
          match = "system_disk"
        }
        minSize = var.local_path_min_size
        grow    = true
      }
      mount = {
        secure = true
      }
    }),
  ]
}

resource "talos_machine_secrets" "this" {
  talos_version = var.talos_version

  lifecycle {
    prevent_destroy = true
  }
}

resource "talos_image_factory_schematic" "this" {
  schematic = yamlencode(local.schematic)
}

data "talos_machine_configuration" "this" {
  cluster_name       = var.name
  cluster_endpoint   = local.endpoint
  machine_type       = "controlplane"
  machine_secrets    = talos_machine_secrets.this.machine_secrets
  talos_version      = var.talos_version
  kubernetes_version = var.kubernetes_version
  config_patches     = local.config_patches
}

resource "talos_machine_configuration_apply" "this" {
  client_configuration        = talos_machine_secrets.this.client_configuration
  machine_configuration_input = data.talos_machine_configuration.this.machine_configuration
  node                        = var.node
  endpoint                    = var.node
}

resource "talos_machine_bootstrap" "this" {
  client_configuration = talos_machine_secrets.this.client_configuration
  node                 = var.node
  endpoint             = var.node

  depends_on = [talos_machine_configuration_apply.this]
}

resource "talos_cluster_kubeconfig" "this" {
  client_configuration = talos_machine_secrets.this.client_configuration
  node                 = var.node
  endpoint             = var.node

  depends_on = [talos_machine_bootstrap.this]
}

data "talos_client_configuration" "this" {
  cluster_name         = var.name
  client_configuration = talos_machine_secrets.this.client_configuration
  endpoints            = [var.node]
  nodes                = [var.node]
}

resource "local_sensitive_file" "kubeconfig" {
  filename        = var.kubeconfig_path
  content         = talos_cluster_kubeconfig.this.kubeconfig_raw
  file_permission = "0600"
}

resource "local_sensitive_file" "talosconfig" {
  filename        = var.talosconfig_path
  content         = data.talos_client_configuration.this.talos_config
  file_permission = "0600"
}
