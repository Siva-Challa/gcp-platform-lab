# Lab 03: VPC networking in Terraform

The same network as the [console](../1-console.md) and [gcloud](../2-gcloud.md) walkthroughs, built as code: a custom-mode VPC with two **private VMs** (no external IP) that reach the internet through **Cloud NAT**, reach Google APIs through **Private Google Access**, talk to each other over an internal firewall rule, and accept SSH **only through IAP**.

## What it builds

```mermaid
flowchart LR
  iap["IAP<br/>35.235.240.0/20"]
  internet(("Internet"))
  subgraph vpc["lab-vpc (custom mode)"]
    subgraph subnet["web-subnet 10.10.0.0/24 · australia-southeast2 · PGA on"]
      vm1["private-01<br/>startup script"]
      vm2["private-02"]
    end
    router["lab-router"] --- nat["lab-nat"]
  end
  iap -->|"tcp:22"| vm1
  vm1 <-->|"icmp/tcp"| vm2
  vm1 --> nat --> internet
```

| Resource | What it does |
|---|---|
| `google_compute_network.lab-vpc` | Custom-mode VPC: `auto_create_subnetworks = false` |
| `google_compute_subnetwork.subnet-web` | `web-subnet`, `10.10.0.0/24` in `australia-southeast2`, `private_ip_google_access = true` |
| `google_compute_router.lab-router` | Regional control plane that holds the NAT config |
| `google_compute_router_nat.lab-nat` | Outbound internet for VMs with no external IP: auto-allocated IPs, all subnet ranges |
| `google_compute_firewall.lab-vpc-allow-ssh-iap` | TCP 22 from IAP's range only, to tag `web` |
| `google_compute_firewall.lab-vpc-allow-internal` | ICMP + all TCP from `10.10.0.0/24`, to tag `web` |
| `google_project_iam_member.vm_log_writer` | `roles/logging.logWriter` for the VMs' service account |
| `google_compute_instance.private-01` | `e2-micro`, Ubuntu 24.04, **no external IP**, tag `web`, runs [`../startup.sh`](../startup.sh) (nginx) |
| `google_compute_instance.private-02` | Same, without the startup script (ping target) |
| `data.google_service_account.service_account` | **Reads** the existing `vm-web-sa`; not created or deleted here |
| `data.google_compute_image.my_image` | Latest `ubuntu-2404-lts-amd64` image |

## How to run it

```powershell
cd 03-vpc/3-terraform
gcloud auth application-default login                  # once: credentials for Terraform

Copy-Item terraform.tfvars.example terraform.tfvars    # then set your project_id

terraform init
terraform fmt
terraform validate
terraform plan -out=tfplan                             # expect: Plan: 9 to add
terraform apply tfplan
```

**Prerequisite:** the service account `vm-web-sa` must already exist (it's read with a data source, not created).

Outputs:

```text
nat_name      = "lab-nat"
ssh_command   = "gcloud compute ssh private-01 --zone=australia-southeast2-a --tunnel-through-iap"
vm_private_ip = {
  "private_01" = "10.10.0.3"
  "private_02" = "10.10.0.2"
}
```

Check it works (allow ~2 minutes for the startup script):

```powershell
gcloud compute ssh private-01 --zone=australia-southeast2-a --tunnel-through-iap `
  --command="systemctl is-active nginx; curl -s ifconfig.me; echo; ping -c 3 private-02"
```

Expect `active`, the **NAT's** IP (the VM has none of its own), and `0% packet loss`.

## What I learned

**`auto_create_subnetworks = false` is required.** Like gcloud, the provider defaults to an **auto-mode** VPC, which creates a subnet in every region. Custom mode has to be asked for.

**No `access_config {}` block = no external IP.** In Lab 02 an empty `access_config {}` gave the VM a public IP. Here the block is left out on purpose, which is what makes the VMs private. On a custom-mode VPC, `network_interface` also needs an explicit **`subnetwork`**.

**`data` vs `resource` for something that already exists.** `vm-web-sa` was kept from earlier labs, so a `resource` block would fail at apply with *409 already exists*. The options:

| Approach | Terraform... |
|---|---|
| `resource` | creates and owns it |
| `import` block + `resource` | takes over the existing one and owns it from then on |
| **`data`** (used here) | only reads it, so `terraform destroy` leaves it alone |

**`.email` vs `.member`.** One data source, two attributes for two jobs:
- the VM's `service_account { email = ... }` says **which identity the VM runs as**, so it needs `.email` (`vm-web-sa@<project>.iam.gserviceaccount.com`)
- `google_project_iam_member` says **what that identity may do**, so it needs `.member` (`serviceAccount:vm-web-sa@...`), which already includes the type prefix

**Implicit vs explicit dependencies.** References create ordering automatically: the NAT references the router, so the router comes first, and `depends_on` there would be redundant. But nothing in `private-01` references the NAT, so Terraform could boot the VM **before NAT exists**, and its startup script would fail (no internet at boot). `depends_on = [google_compute_router_nat.lab-nat]` on `private-01` fixes that hidden ordering. `private-02` has no script, so it doesn't wait.

**Creation order decided the IPs.** Because `private-02` doesn't wait for the NAT, it was created first and took `10.10.0.2`, while `private-01` got `10.10.0.3`. My test pinged `10.10.0.3` from `private-01` and got **0.02 ms**: it was pinging **itself**. A real VM-to-VM ping is ~0.3–0.5 ms. Lesson: don't hard-code automatically assigned IPs in tests. Use VM names (internal DNS), the `vm_private_ip` output, or fixed addresses (`network_ip`).

**Terraform needs the full word `yes`** to apply. `y` cancels.

## Troubleshooting

### `connectex: An attempt was made to access a socket in a way forbidden by its access permissions`
The same Windows error as Labs 01 and 02, on the first `plan`: each Terraform folder downloads **its own copy** of the Google provider `.exe`, and Windows blocks the new program's first connection. Re-running `plan` worked. For a permanent fix, set `TF_PLUGIN_CACHE_DIR` so every lab shares one provider binary:

```powershell
mkdir $env:APPDATA\terraform.d\plugin-cache -Force
[Environment]::SetEnvironmentVariable("TF_PLUGIN_CACHE_DIR", "$env:APPDATA\terraform.d\plugin-cache", "User")
```

### Caught in review, before apply
- **SA already exists:** a `resource "google_service_account"` for `vm-web-sa` would fail with 409. Fixed by reading it with a `data` block.
- **Ports on ICMP:** `ports` is only valid for TCP, UDP and SCTP, so an `allow { protocol = "icmp" }` block must have no `ports`.
- **Region vs zone:** the subnet's `region` was first set to `australia-southeast2-a`, which is a zone.

## Clean up

```powershell
terraform destroy
gcloud compute instances list     # Listed 0 items.
gcloud compute networks list      # only "default" remains
```

`vm-web-sa` is **not** deleted, because Terraform only read it.
