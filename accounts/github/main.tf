module "repository" {
  source   = "../../modules/github-repository"
  for_each = local.repositories

  name                    = each.key
  description             = each.value.description
  topics                  = each.value.topics
  merge_methods           = try(each.value.merge_methods, ["squash"])
  auto_merge              = try(each.value.auto_merge, false)
  squash_keeps_title_only = try(each.value.squash_keeps_title_only, false)
  suggest_branch_updates  = try(each.value.suggest_branch_updates, false)
  web_commit_signoff      = try(each.value.web_commit_signoff, false)
  required_checks         = concat(local.common_checks, each.value.checks)
  checks_need_newest_main = try(each.value.checks_need_newest_main, false)
  immutable_tags          = try(each.value.immutable_tags, [])
  environments            = try(each.value.environments, [])
}
