mock_provider "talos" {}

mock_provider "local" {}

override_resource {
  target          = talos_image_factory_schematic.this
  override_during = plan
  values = {
    id = "376567988ad370138ad8b2698212367b8edcb69b5fd68c80be1f2ec7d603b4ba"
  }
}

override_resource {
  target          = talos_cluster_kubeconfig.this
  override_during = plan
  values = {
    kubeconfig_raw = "kubeconfig-of-talos-test-01"
  }
}

variables {
  name               = "talos-test-01"
  node               = "192.0.2.10"
  hostname           = "olympus"
  talos_version      = "v1.14.8"
  kubernetes_version = "1.37.0"
  architecture       = "arm64"
  overlay = {
    image = "siderolabs/sbc-raspberrypi"
    name  = "rpi_generic"
  }
  kubeconfig_path  = "kubeconfig"
  talosconfig_path = "talosconfig"
}

run "the_schematic_has_the_raspberry_pi_overlay_only" {
  command = plan

  assert {
    condition = yamldecode(talos_image_factory_schematic.this.schematic) == {
      overlay = {
        image = "siderolabs/sbc-raspberrypi"
        name  = "rpi_generic"
      }
    }
    error_message = "The schematic must hold the rpi_generic overlay of siderolabs/sbc-raspberrypi and nothing else."
  }

  assert {
    condition     = output.installer_image == "factory.talos.dev/metal-installer/376567988ad370138ad8b2698212367b8edcb69b5fd68c80be1f2ec7d603b4ba:v1.14.8"
    error_message = "The installer image must be the Image Factory metal installer of the schematic at talos_version."
  }

  assert {
    condition     = output.disk_image_url == "https://factory.talos.dev/image/376567988ad370138ad8b2698212367b8edcb69b5fd68c80be1f2ec7d603b4ba/v1.14.8/metal-arm64.raw.xz"
    error_message = "The disk image must be the arm64 metal image of the schematic at talos_version."
  }
}

run "the_schematic_is_vanilla_without_an_overlay" {
  command = plan

  variables {
    overlay = null
  }

  assert {
    condition     = yamldecode(talos_image_factory_schematic.this.schematic) == { customization = {} }
    error_message = "Without an overlay, the schematic must be the vanilla one."
  }
}

run "the_single_node_is_a_control_plane_that_runs_workloads" {
  command = plan

  assert {
    condition     = data.talos_machine_configuration.this.machine_type == "controlplane"
    error_message = "The single node must be a control plane."
  }

  assert {
    condition     = data.talos_machine_configuration.this.cluster_endpoint == "https://192.0.2.10:6443"
    error_message = "The cluster endpoint must be the API server of the node."
  }

  assert {
    condition = alltrue([
      data.talos_machine_configuration.this.cluster_name == "talos-test-01",
      data.talos_machine_configuration.this.talos_version == "v1.14.8",
      data.talos_machine_configuration.this.kubernetes_version == "1.37.0",
      talos_machine_secrets.this.talos_version == "v1.14.8",
    ])
    error_message = "The configuration and the secrets must use the cluster name, Talos and Kubernetes versions given."
  }

  assert {
    condition = [
      for p in data.talos_machine_configuration.this.config_patches : yamldecode(p)
      if yamldecode(p).kind == "KubeNodeConfig"
      ] == [
      { apiVersion = "v1alpha1", kind = "KubeNodeConfig", "$patch" = "delete" },
      {
        apiVersion = "v1alpha1"
        kind       = "KubeNodeConfig"
        labels = {
          "node-role.kubernetes.io/control-plane"                   = ""
          "node.kubernetes.io/exclude-from-external-load-balancers" = ""
        }
      },
    ]
    error_message = "KubeNodeConfig must be replaced by one with the control-plane labels and no NoSchedule taint."
  }

  assert {
    condition = [
      for p in data.talos_machine_configuration.this.config_patches : yamldecode(p)
      if yamldecode(p).kind == "HostnameConfig"
      ] == [
      { apiVersion = "v1alpha1", kind = "HostnameConfig", "$patch" = "delete" },
      { apiVersion = "v1alpha1", kind = "HostnameConfig", hostname = "olympus" },
    ]
    error_message = "HostnameConfig must be replaced by the static hostname, which conflicts with the generated auto: stable."
  }

  assert {
    condition = [
      for p in data.talos_machine_configuration.this.config_patches : yamldecode(p)
      if yamldecode(p).kind == "UnattendedInstallConfig"
      ] == [{
        apiVersion = "v1alpha1"
        kind       = "UnattendedInstallConfig"
        installer  = { image = "factory.talos.dev/metal-installer/376567988ad370138ad8b2698212367b8edcb69b5fd68c80be1f2ec7d603b4ba:v1.14.8" }
        provisioning = {
          diskSelector = { match = "disk.dev_path == \"/dev/sda\"" }
          wipe         = false
        }
    }]
    error_message = "The install must use the schematic installer on /dev/sda without wiping it."
  }
}

run "no_cni_and_no_kube_proxy_for_cilium_through_kubeprism" {
  command = plan

  assert {
    condition = contains(
      [for p in data.talos_machine_configuration.this.config_patches : yamldecode(p)],
      { apiVersion = "v1alpha1", kind = "KubeFlannelCNIConfig", "$patch" = "delete" },
    )
    error_message = "The Flannel document must be deleted: Cilium is the CNI, installed by the bootstrap."
  }

  assert {
    condition = contains(
      [for p in data.talos_machine_configuration.this.config_patches : yamldecode(p)],
      { apiVersion = "v1alpha1", kind = "KubeProxyConfig", enabled = false },
    )
    error_message = "kube-proxy must be disabled: Cilium replaces it."
  }

  assert {
    condition = contains(
      [for p in data.talos_machine_configuration.this.config_patches : yamldecode(p)],
      { apiVersion = "v1alpha1", kind = "KubePrismConfig", port = 7445 },
    )
    error_message = "KubePrism must be enabled on localhost:7445, the API server address of Cilium on Talos."
  }

  assert {
    condition = alltrue([
      for p in data.talos_machine_configuration.this.config_patches :
      !can(yamldecode(p).cluster.network.cni) && !can(yamldecode(p).cluster.proxy)
    ])
    error_message = "No patch may set the deprecated cluster.network.cni or cluster.proxy, which the multi-document configuration replaces."
  }
}

run "the_local_path_provisioner_volume_is_a_partition_of_the_system_disk" {
  command = plan

  assert {
    condition = [
      for p in data.talos_machine_configuration.this.config_patches : yamldecode(p)
      if yamldecode(p).kind == "UserVolumeConfig"
      ] == [{
        apiVersion = "v1alpha1"
        kind       = "UserVolumeConfig"
        name       = "local-path-provisioner"
        volumeType = "partition"
        provisioning = {
          diskSelector = { match = "system_disk" }
          minSize      = "20GiB"
          grow         = true
        }
        mount = { secure = true }
    }]
    error_message = "The only user volume must be the local-path-provisioner partition of the system disk, mounted at /var/mnt/local-path-provisioner with nosuid, nodev and noexec."
  }

  assert {
    condition = contains(
      [for p in data.talos_machine_configuration.this.config_patches : yamldecode(p)],
      { apiVersion = "v1alpha1", kind = "VolumeConfig", name = "EPHEMERAL", provisioning = { maxSize = "64GiB" } },
    )
    error_message = "EPHEMERAL must be capped to leave the rest of the system disk to the user volume."
  }
}

run "nothing_at_runtime_depends_on_the_public_discovery_service" {
  command = plan

  assert {
    condition = contains(
      [for p in data.talos_machine_configuration.this.config_patches : yamldecode(p)],
      { apiVersion = "v1alpha1", kind = "DiscoveryServiceConfig", name = "default", "$patch" = "delete" },
    )
    error_message = "The discovery service document must be deleted: a single node needs no discovery.talos.dev."
  }
}

run "the_configuration_is_applied_bootstrapped_and_read_on_the_node" {
  command = plan

  assert {
    condition = alltrue([
      talos_machine_configuration_apply.this.node == "192.0.2.10",
      talos_machine_bootstrap.this.node == "192.0.2.10",
      talos_cluster_kubeconfig.this.node == "192.0.2.10",
    ])
    error_message = "The configuration must be applied to, bootstrapped on and read from the node."
  }

  assert {
    condition     = data.talos_client_configuration.this.endpoints == tolist(["192.0.2.10"]) && data.talos_client_configuration.this.nodes == tolist(["192.0.2.10"])
    error_message = "The talosconfig must point at the node."
  }
}

run "the_kubeconfig_and_talosconfig_are_written_to_private_files" {
  command = plan

  assert {
    condition     = output.kubeconfig_path == "kubeconfig" && output.talosconfig_path == "talosconfig"
    error_message = "The outputs must be the files given."
  }

  assert {
    condition     = nonsensitive(local_sensitive_file.kubeconfig.content) == "kubeconfig-of-talos-test-01"
    error_message = "The kubeconfig file must hold the cluster kubeconfig."
  }

  assert {
    condition     = local_sensitive_file.kubeconfig.file_permission == "0600" && local_sensitive_file.talosconfig.file_permission == "0600"
    error_message = "Both files must be readable by their owner only."
  }
}

run "a_cluster_name_starts_with_talos" {
  command = plan

  variables {
    name = "kind-loc-01"
  }

  expect_failures = [var.name]
}

run "the_node_is_an_ipv4_address" {
  command = plan

  variables {
    node = "olympus"
  }

  expect_failures = [var.node]
}
