output "zone_id" {
  description = "ID of the Cloudflare zone"
  value       = cloudflare_zone.this.id
}

output "zone_name_servers" {
  description = "Cloudflare nameservers to set at the domain's registrar"
  value       = cloudflare_zone.this.name_servers
}
