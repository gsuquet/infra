resource "github_repository" "this" {
  name        = var.name
  description = var.description
  topics      = var.topics
  visibility  = var.private ? "private" : "public"
  auto_init   = true

  has_issues   = true
  has_projects = true
  has_wiki     = true

  allow_squash_merge     = contains(var.merge_methods, "squash")
  allow_rebase_merge     = contains(var.merge_methods, "rebase")
  allow_merge_commit     = contains(var.merge_methods, "merge")
  allow_auto_merge       = var.auto_merge
  allow_update_branch    = var.suggest_branch_updates
  delete_branch_on_merge = true

  squash_merge_commit_title   = var.squash_keeps_title_only ? "PR_TITLE" : "COMMIT_OR_PR_TITLE"
  squash_merge_commit_message = var.squash_keeps_title_only ? "BLANK" : "COMMIT_MESSAGES"
  web_commit_signoff_required = var.web_commit_signoff

  archive_on_destroy = true

  dynamic "security_and_analysis" {
    for_each = local.secret_scanning

    content {
      secret_scanning {
        status = security_and_analysis.value
      }

      secret_scanning_push_protection {
        status = security_and_analysis.value
      }
    }
  }

  lifecycle {
    prevent_destroy = true
    ignore_changes  = [auto_init, merge_commit_title, merge_commit_message]
  }
}

resource "github_repository_vulnerability_alerts" "this" {
  repository = github_repository.this.name
  enabled    = true
}

resource "github_actions_repository_permissions" "this" {
  repository           = github_repository.this.name
  enabled              = true
  allowed_actions      = "all"
  sha_pinning_required = true
}

resource "github_workflow_repository_permissions" "this" {
  repository                       = github_repository.this.name
  default_workflow_permissions     = "read"
  can_approve_pull_request_reviews = false
}

resource "github_repository_ruleset" "main" {
  repository  = github_repository.this.name
  name        = "main"
  target      = "branch"
  enforcement = "active"

  conditions {
    ref_name {
      include = ["refs/heads/main"]
      exclude = []
    }
  }

  rules {
    deletion            = true
    non_fast_forward    = true
    required_signatures = true

    pull_request {
      allowed_merge_methods = var.merge_methods
    }

    dynamic "required_status_checks" {
      for_each = length(var.required_checks) > 0 ? [var.required_checks] : []

      content {
        strict_required_status_checks_policy = var.checks_need_newest_main

        dynamic "required_check" {
          for_each = required_status_checks.value

          content {
            context        = required_check.value
            integration_id = local.github_actions_app_id
          }
        }
      }
    }
  }
}

resource "github_repository_ruleset" "generated" {
  count = length(var.generated_branches) > 0 ? 1 : 0

  repository  = github_repository.this.name
  name        = "generated branches"
  target      = "branch"
  enforcement = "active"

  conditions {
    ref_name {
      include = [for branch in var.generated_branches : "refs/heads/${branch}"]
      exclude = []
    }
  }

  rules {
    deletion         = true
    non_fast_forward = true
  }
}

resource "github_repository_ruleset" "tags" {
  count = length(var.immutable_tags) > 0 ? 1 : 0

  repository  = github_repository.this.name
  name        = "published tags"
  target      = "tag"
  enforcement = "active"

  conditions {
    ref_name {
      include = [for pattern in var.immutable_tags : "refs/tags/${pattern}"]
      exclude = []
    }
  }

  rules {
    deletion         = true
    update           = true
    non_fast_forward = true
  }
}

resource "github_repository_environment" "this" {
  for_each = var.environments

  repository  = github_repository.this.name
  environment = each.key

  deployment_branch_policy {
    protected_branches     = false
    custom_branch_policies = true
  }
}

resource "github_repository_environment_deployment_policy" "main" {
  for_each = var.environments

  repository     = github_repository.this.name
  environment    = github_repository_environment.this[each.key].environment
  branch_pattern = "main"
}

resource "github_actions_environment_secret" "this" {
  for_each = local.environment_secrets

  repository  = github_repository.this.name
  environment = github_repository_environment_deployment_policy.main[each.value.environment].environment
  secret_name = each.value.name
  value       = var.environments[each.value.environment][each.value.name]
}
