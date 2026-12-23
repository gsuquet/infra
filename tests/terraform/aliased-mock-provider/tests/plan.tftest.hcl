mock_provider "terraform" {
  alias = "mocked"
}

run "plans" {
  command = plan
}
