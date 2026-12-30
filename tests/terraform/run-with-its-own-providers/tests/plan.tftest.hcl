mock_provider "terraform" {}

run "plans" {
  command = plan

  providers = {
    terraform = terraform
  }
}
