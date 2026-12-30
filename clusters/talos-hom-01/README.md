# talos-hom-01

Terraform root that creates `talos-hom-01`, the production cluster: one Talos node on `olympus`, a Raspberry Pi 4
(8 GiB, arm64) that boots from a USB SSD, through [`modules/talos-cluster`](../../modules/talos-cluster).

Agents never apply this root, plan it against its backend, nor run a `cluster:*` task on it: its state holds the
machine secrets of the cluster.

## What it creates

- the machine secrets, kept in state; `talos_machine_secrets` has `prevent_destroy`, so `cluster:down` fails here;
- an Image Factory schematic with the `rpi_generic` overlay of `siderolabs/sbc-raspberrypi` and no extension;
- the machine configuration of a control plane that runs workloads, applied to the node, then the etcd bootstrap;
- `kubeconfig` and `talosconfig` beside this file, mode 0600, git-ignored.

| Setting | Value | Why |
|---|---|---|
| Talos | v1.14.8 | Supports Kubernetes 1.33 to 1.37 ([support matrix](https://docs.siderolabs.com/talos/latest/getting-started/support-matrix)) |
| Kubernetes | 1.37.0 | The `kubernetesVersion` of the kind clusters |
| CNI | none: the `KubeFlannelCNIConfig` document is deleted | The bootstrap installs Cilium |
| kube-proxy | `KubeProxyConfig` with `enabled: false` | Cilium replaces it |
| KubePrism | `KubePrismConfig` on port 7445 | Cilium reaches the API server on `localhost:7445` |
| Control-plane taint | `KubeNodeConfig` without the `NoSchedule` taint | The single node runs every workload |
| Hostname | `HostnameConfig` with `hostname: olympus` | Replaces the generated `auto: stable`, which conflicts with it |
| Discovery | `DiscoveryServiceConfig` deleted | One node needs no `discovery.talos.dev` at runtime |
| Install | `UnattendedInstallConfig` on `/dev/sda`, `wipe: false`, installer of the schematic | Upgrades use the same overlay |
| `EPHEMERAL` | at most 64 GiB | Leaves the rest of the SSD to the user volume |
| User volume | `local-path-provisioner` partition of the system disk, at least 20 GiB, grows over the free space, mounted `secure` (nosuid, nodev, noexec) | `local-path-provisioner` writes under `/var/mnt/local-path-provisioner`; its helper pods run `sh` from their image on a ConfigMap script, and only `mkdir` and `rm -rf` in the volume |

The user volume is a partition, not a `directory` volume: a directory lives on `EPHEMERAL`, so a full volume would
fill the space of images, logs and `emptyDir` and evict pods, as the
[user volume docs](https://docs.siderolabs.com/talos/v1.14/configure-your-talos-cluster/storage-and-disk-management/disk-management/user)
warn. `EPHEMERAL` grows over the whole system disk unless capped, hence `maxSize`. Talos applies both only when the
volume is first provisioned: changing a size later means writing the disk image again.

The state lives in the R2 state bucket of [`accounts/cloudflare`](../../accounts/cloudflare), under the key
`clusters/talos-hom-01/terraform.tfstate`. `pass/state.env` links to its credentials file; the `cluster:*` tasks
run Terraform through `pass-cli run --env-file pass/state.env`.

## Install olympus

Prerequisites: a DHCP reservation for `olympus` on the router, a Raspberry Pi EEPROM recent enough to boot from USB,
`pass-cli login`, and the reserved address in the git-ignored `local.auto.tfvars`:

```sh
cd clusters/talos-hom-01
printf 'node = "<reserved IPv4 address>"\n' > local.auto.tfvars
```

1. Create the schematic only, which calls Image Factory and not the node, then read the disk image URL:

    ```sh
    pass-cli run --env-file pass/state.env -- terraform init
    pass-cli run --env-file pass/state.env -- terraform apply -target=module.cluster.talos_image_factory_schematic.this
    pass-cli run --env-file pass/state.env -- terraform output -raw disk_image_url
    ```

2. Write the image to the USB SSD from another machine, after checking the device name:

    ```sh
    curl -fLO "<disk_image_url>"
    xz -d metal-arm64.raw.xz
    sudo dd if=metal-arm64.raw of=/dev/<ssd> conv=fsync bs=4M
    ```

3. Boot `olympus` from the SSD. Talos waits in maintenance mode on its reserved address.
4. Review the plan, then create the cluster: Terraform applies the configuration, bootstraps etcd and writes
   `kubeconfig` and `talosconfig`.

    ```sh
    pass-cli run --env-file pass/state.env -- terraform plan
    cd ../..
    mise run cluster:up talos-hom-01
    ```

    The bootstrap reads gitops-platform `main`: merge the promotion pull requests of every component of
    `cluster.yaml` there first (`mise run promote talos-hom-01 <component>`).

5. Seed the Secrets of `secrets/`, among them the Cloudflare Tunnel token, an output of
   [`accounts/cloudflare`](../../accounts/cloudflare/README.md#cloudflare-tunnel) once its tunnel is applied.
   `cloudflared` stays unready until then.

    ```sh
    mise run cluster:secrets talos-hom-01
    ```

6. Once the bootstrap has handed the cluster to Argo CD, check it:

    ```sh
    mise run cluster:check talos-hom-01
    ```

Talos and Kubernetes upgrades are out of scope: `installer_image` is the image a `talosctl upgrade` uses.
