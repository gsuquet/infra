locals {
  existing_repositories = toset(["atrium", "gitops-platform", "gitops-tenants", "helm-charts", "infra"])

  existing_main_rulesets = {
    "atrium"          = 30793225
    "gitops-platform" = 28347131
    "gitops-tenants"  = 28336738
    "infra"           = 27616475
  }
}

import {
  for_each = var.is_test ? [] : local.existing_repositories
  to       = module.repository[each.key].github_repository.this
  id       = each.key
}

import {
  for_each = var.is_test ? [] : local.existing_repositories
  to       = module.repository[each.key].github_actions_repository_permissions.this
  id       = each.key
}

import {
  for_each = var.is_test ? [] : local.existing_repositories
  to       = module.repository[each.key].github_workflow_repository_permissions.this
  id       = each.key
}

import {
  for_each = var.is_test ? {} : local.existing_main_rulesets
  to       = module.repository[each.key].github_repository_ruleset.main
  id       = "${each.key}:${each.value}"
}
