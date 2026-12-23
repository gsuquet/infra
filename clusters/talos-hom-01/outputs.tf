output "kubeconfig_path" {
  description = "Kubeconfig file of the cluster; every cluster root has this output, the cluster:* tasks read it"
  value       = module.cluster.kubeconfig_path
}

output "talosconfig_path" {
  description = "talosctl client configuration of the cluster: talosctl --talosconfig <path>"
  value       = module.cluster.talosconfig_path
}

output "installer_image" {
  description = "Image Factory installer image of the node, for a later talosctl upgrade"
  value       = module.cluster.installer_image
}

output "disk_image_url" {
  description = "Image Factory disk image to write to the USB SSD of olympus before the first apply"
  value       = module.cluster.disk_image_url
}
