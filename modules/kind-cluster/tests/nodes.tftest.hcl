mock_provider "kind" {}

variables {
  name            = "kind-test-01"
  kubeconfig_path = "kubeconfig"
  node_image      = "kindest/node:v1.37.0"
}

run "no_worker_gives_a_control_plane_alone" {
  command = plan

  variables {
    workers = 0
  }

  assert {
    condition     = kind_cluster.this.kind_config[0].node[*].role == tolist(["control-plane"])
    error_message = "workers = 0 must give one control-plane node and nothing else."
  }
}

run "no_worker_is_the_default" {
  command = plan

  assert {
    condition     = kind_cluster.this.kind_config[0].node[*].role == tolist(["control-plane"])
    error_message = "A cluster that sets no workers must have one control-plane node and nothing else."
  }
}

run "two_workers_are_added_to_the_control_plane" {
  command = plan

  variables {
    workers = 2
  }

  assert {
    condition     = kind_cluster.this.kind_config[0].node[*].role == tolist(["control-plane", "worker", "worker"])
    error_message = "workers = 2 must give one control plane and two workers."
  }
}

run "every_node_uses_the_pinned_node_image" {
  command = plan

  variables {
    workers = 2
  }

  assert {
    condition     = kind_cluster.this.node_image == "kindest/node:v1.37.0"
    error_message = "The cluster must use node_image."
  }

  assert {
    condition     = alltrue([for node in kind_cluster.this.kind_config[0].node : node.image == null])
    error_message = "No node may set an image of its own, which would replace node_image."
  }
}

run "a_negative_number_of_workers_is_refused" {
  command = plan

  variables {
    workers = -1
  }

  expect_failures = [var.workers]
}

run "a_fraction_of_a_worker_is_refused" {
  command = plan

  variables {
    workers = 1.5
  }

  expect_failures = [var.workers]
}
