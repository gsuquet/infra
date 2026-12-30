removed {
  from = cloudflare_r2_bucket.state

  lifecycle {
    destroy = false
  }
}

removed {
  from = cloudflare_r2_bucket.tenants_state

  lifecycle {
    destroy = false
  }
}
