data "terraform_remote_state" "cloudflare" {
  backend = "s3"

  config = {
    bucket = "terraform-state"
    key    = "accounts/cloudflare/terraform.tfstate"
    region = "auto"

    skip_credentials_validation = true
    skip_metadata_api_check     = true
    skip_region_validation      = true
    skip_requesting_account_id  = true
    skip_s3_checksum            = true
    use_path_style              = true
  }
}

resource "random_bytes" "tenants_state_encryption_key" {
  length = 32

  lifecycle {
    prevent_destroy = true
  }
}

module "repository" {
  source   = "../../modules/github-repository"
  for_each = local.repositories

  name                    = each.key
  description             = each.value.description
  topics                  = each.value.topics
  private                 = try(each.value.private, false)
  merge_methods           = try(each.value.merge_methods, ["squash"])
  auto_merge              = try(each.value.auto_merge, false)
  squash_keeps_title_only = try(each.value.squash_keeps_title_only, false)
  suggest_branch_updates  = try(each.value.suggest_branch_updates, false)
  web_commit_signoff      = try(each.value.web_commit_signoff, false)
  required_checks         = concat(local.common_checks, each.value.checks)
  checks_need_newest_main = try(each.value.checks_need_newest_main, false)
  immutable_tags          = try(each.value.immutable_tags, [])
  generated_branches      = try(each.value.generated_branches, [])
  environments            = lookup(local.environments, each.key, {})
}
