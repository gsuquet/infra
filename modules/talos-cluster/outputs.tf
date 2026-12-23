output "kubeconfig_path" {
  description = "Kubeconfig file of the cluster"
  value       = local_sensitive_file.kubeconfig.filename
}

output "talosconfig_path" {
  description = "talosctl client configuration file of the cluster"
  value       = local_sensitive_file.talosconfig.filename
}

output "schematic_id" {
  description = "Image Factory schematic of the node image"
  value       = talos_image_factory_schematic.this.id
}

output "installer_image" {
  description = "Image Factory installer image the machine configuration installs and upgrades from"
  value       = local.installer_image
}

output "disk_image_url" {
  description = "Image Factory disk image to write to the system disk before the first apply"
  value       = local.disk_image_url
}
