terraform {
  backend "s3" {
    # key keeps its landing-zone/ path: a state key does not have to follow its folder.
    bucket       = "terraform-state"
    key          = "landing-zone/cloudflare/terraform.tfstate"
    region       = "auto"
    use_lockfile = true

    skip_credentials_validation = true
    skip_metadata_api_check     = true
    skip_region_validation      = true
    skip_requesting_account_id  = true
    skip_s3_checksum            = true
    use_path_style              = true
  }
}
