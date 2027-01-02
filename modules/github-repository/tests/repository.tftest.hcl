mock_provider "github" {}

variables {
  name            = "example"
  description     = "An example"
  required_checks = ["title", "secrets"]
  environments    = { production = { TOKEN = "secret-value" } }
}

run "main_takes_signed_pull_requests_with_green_checks_only" {
  command = plan

  assert {
    condition = alltrue([
      github_repository_ruleset.main.enforcement == "active",
      github_repository_ruleset.main.conditions[0].ref_name[0].include == tolist(["refs/heads/main"]),
      github_repository_ruleset.main.rules[0].deletion,
      github_repository_ruleset.main.rules[0].non_fast_forward,
      github_repository_ruleset.main.rules[0].required_signatures,
      length(github_repository_ruleset.main.rules[0].pull_request) == 1,
      length(github_repository_ruleset.main.bypass_actors) == 0,
    ])
    error_message = "Nobody may delete or rewrite main, or skip the pull request."
  }

  assert {
    condition     = toset([for c in github_repository_ruleset.main.rules[0].required_status_checks[0].required_check : "${c.context} ${c.integration_id}"]) == toset(["title 15368", "secrets 15368"])
    error_message = "Each check must come from GitHub Actions."
  }
}

run "a_repository_is_public_and_scanned_for_secrets" {
  command = plan

  assert {
    condition = alltrue([
      github_repository.this.visibility == "public",
      github_repository.this.security_and_analysis[0].secret_scanning[0].status == "enabled",
      github_repository.this.security_and_analysis[0].secret_scanning_push_protection[0].status == "enabled",
    ])
    error_message = "A repository must be public by default, and GitHub must refuse a push that holds a secret."
  }
}

run "a_private_repository_keeps_the_rules_of_main" {
  command = plan

  variables {
    private = true
  }

  assert {
    condition = alltrue([
      github_repository.this.visibility == "private",
      github_repository_ruleset.main.enforcement == "active",
      github_repository_ruleset.main.rules[0].required_signatures,
      length(github_repository_ruleset.main.rules[0].pull_request) == 1,
    ])
    error_message = "A private repository must have the same rules on main as a public one."
  }
}

run "a_private_repository_asks_for_no_secret_scanning" {
  command = plan

  variables {
    private = true
  }

  assert {
    condition     = length(local.secret_scanning) == 0
    error_message = "GitHub refuses secret scanning on a private repository outside an organization."
  }
}

run "no_check_means_no_rule_about_checks" {
  command = plan

  variables {
    required_checks = []
  }

  assert {
    condition     = length(github_repository_ruleset.main.rules[0].required_status_checks) == 0
    error_message = "GitHub refuses a rule about checks that names none."
  }
}

run "the_repository_and_main_allow_the_same_merges" {
  command = plan

  assert {
    condition = alltrue([
      github_repository.this.allow_squash_merge,
      !github_repository.this.allow_rebase_merge,
      !github_repository.this.allow_merge_commit,
      github_repository_ruleset.main.rules[0].pull_request[0].allowed_merge_methods == tolist(["squash"]),
    ])
    error_message = "A repository must squash only by default."
  }
}

run "workflows_read_only_and_run_pinned_actions" {
  command = plan

  assert {
    condition = alltrue([
      github_actions_repository_permissions.this.sha_pinning_required,
      github_workflow_repository_permissions.this.default_workflow_permissions == "read",
      !github_workflow_repository_permissions.this.can_approve_pull_request_reviews,
    ])
    error_message = "A workflow must read only, approve nothing and pin its actions."
  }
}

run "only_main_reaches_an_environment" {
  command = plan

  assert {
    condition = alltrue([
      github_repository_environment.this["production"].deployment_branch_policy[0].custom_branch_policies,
      !github_repository_environment.this["production"].deployment_branch_policy[0].protected_branches,
      github_repository_environment_deployment_policy.main["production"].branch_pattern == "main",
    ])
    error_message = "The environment must let in main alone."
  }
}

run "an_environment_gets_its_secrets" {
  command = plan

  assert {
    condition = alltrue([
      length(github_actions_environment_secret.this) == 1,
      github_actions_environment_secret.this["production/TOKEN"].environment == "production",
      github_actions_environment_secret.this["production/TOKEN"].secret_name == "TOKEN",
      nonsensitive(github_actions_environment_secret.this["production/TOKEN"].value) == "secret-value",
    ])
    error_message = "The environment must hold the given secret and no other."
  }
}

run "published_tags_never_change" {
  command = plan

  variables {
    immutable_tags = ["*-*.*.*"]
  }

  assert {
    condition = alltrue([
      github_repository_ruleset.tags[0].target == "tag",
      github_repository_ruleset.tags[0].conditions[0].ref_name[0].include == tolist(["refs/tags/*-*.*.*"]),
      github_repository_ruleset.tags[0].rules[0].update,
      github_repository_ruleset.tags[0].rules[0].deletion,
    ])
    error_message = "Nobody may move or delete a published tag."
  }
}

run "a_branch_that_a_job_writes_keeps_its_history" {
  command = plan

  variables {
    generated_branches = ["rendered"]
  }

  assert {
    condition = alltrue([
      github_repository_ruleset.generated[0].enforcement == "active",
      github_repository_ruleset.generated[0].target == "branch",
      github_repository_ruleset.generated[0].conditions[0].ref_name[0].include == tolist(["refs/heads/rendered"]),
      github_repository_ruleset.generated[0].rules[0].deletion,
      github_repository_ruleset.generated[0].rules[0].non_fast_forward,
      length(github_repository_ruleset.generated[0].bypass_actors) == 0,
    ])
    error_message = "Nobody may delete or rewrite a branch that a job writes."
  }

  assert {
    condition     = length(github_repository_ruleset.generated[0].rules[0].pull_request) == 0 && github_repository_ruleset.generated[0].rules[0].required_signatures != true
    error_message = "The job must be able to push its commits, which nobody signs."
  }
}

run "no_generated_branch_means_no_rule_for_it" {
  command = plan

  assert {
    condition     = length(github_repository_ruleset.generated) == 0
    error_message = "A repository without such a branch must not have the rule."
  }
}

run "an_unknown_merge_method_is_refused" {
  command = plan

  variables {
    merge_methods = ["octopus"]
  }

  expect_failures = [var.merge_methods]
}
