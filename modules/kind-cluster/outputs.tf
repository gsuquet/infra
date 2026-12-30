output "kubeconfig_path" {
  description = "Kubeconfig file of the cluster"
  value       = kind_cluster.this.kubeconfig_path
}
