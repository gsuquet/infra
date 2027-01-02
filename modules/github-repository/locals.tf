locals {
  github_actions_app_id = 15368

  environment_secrets = merge([
    for environment, secrets in var.environments : {
      for name in keys(secrets) : "${environment}/${name}" => { environment = environment, name = name }
    }
  ]...)
}
