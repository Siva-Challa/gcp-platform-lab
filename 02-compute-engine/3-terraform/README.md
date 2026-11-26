# Lab 02: Compute Engine in Terraform

The same setup as the [console](../1-console.md) and [gcloud](../2-gcloud.md) walkthroughs, built as code: an nginx VM running as a least-privilege service account, reachable over HTTP and over SSH only through IAP.

## What it builds

| Resource | What it does |
|---|---|
| `google_service_account.service_account` | `vm-web-sa`, the identity the VM runs as (instead of the default Compute SA, which has Editor) |
| `google_project_iam_member.vm_iam_member` | Grants that SA one role: `roles/logging.logWriter` |
| `google_compute_firewall.vm_firewall` | Allows TCP 80 from anywhere to VMs tagged `web` |
| `google_compute_firewall.allow_ssh_iap` | Allows TCP 22 **only from IAP's range** (`35.235.240.0/20`) to VMs tagged `web` |
| `data.google_compute_image.my_image` | Looks up the latest `ubuntu-2404-lts-amd64` image (read only, not created) |
| `google_compute_instance.web_server` | `vm-web-01`, an `e2-micro` with tag `web`, running as `vm-web-sa`, with nginx installed by [`../startup.sh`](../startup.sh) |

## How to run it

```powershell
cd 02-compute-engine/3-terraform
gcloud auth application-default login     # once: credentials for Terraform

Copy-Item terraform.tfvars.example terraform.tfvars   # then set your project_id

terraform init
terraform fmt
terraform validate
terraform plan -out=tfplan                # save the plan you reviewed...
terraform apply tfplan                    # ...and apply exactly that plan
```

Outputs:

```text
external_ip = "<EXTERNAL_IP>"
sa_email    = "vm-web-sa@<PROJECT_ID>.iam.gserviceaccount.com"
ssh_command = "gcloud compute ssh vm-web-01 --zone=australia-southeast2-a --tunnel-through-iap"
```

Check it works (allow 1–2 minutes for the startup script):

```powershell
curl.exe -I "http://$(terraform output -raw external_ip)"   # expect 200 OK, Server: nginx
terraform output -raw ssh_command                           # copy and run it to SSH in through IAP
```

## What I learned

**Known vs "known after apply."** The SA's email appeared in the plan already filled in, because it's always `<account_id>@<project>.iam.gserviceaccount.com`. In Lab 01, the custom role's `name` only appeared after apply. Terraform shows a value at plan time only when the provider can compute it without asking the API.

**References set the order.** The IAM member and the instance both reference the SA, so Terraform creates the SA first. The firewall rules don't depend on anything, so they're created in parallel. `destroy` runs in reverse.

**IAM resources: `_member` vs `_binding` vs `_policy`.** `google_project_iam_member` adds one member to one role and leaves everything else alone. `_binding` owns *all* members of a role, and `_policy` owns the *whole* project policy, so it can remove your own access. I used `_member`.

**An empty `access_config {}` block is what gives the VM a public IP.** Leaving it out means internal IP only.

**A firewall rule with no `source_ranges` defaults to `0.0.0.0/0`.** My first draft of the SSH rule left it out, which would have opened port 22 to the internet. Always set it explicitly.

**`file("${path.module}/../startup.sh")` reads the script.** A plain string like `"../startup.sh"` becomes the script's *contents*, the same mistake as `--metadata` vs `--metadata-from-file` in gcloud. `path.module` makes the path relative to this folder, not to wherever Terraform is run from.

## Break-it drill: changing the startup script

| Change | Plan | Effect |
|---|---|---|
| Edit the script while using `metadata_startup_script` | `-/+` replace, `# forces replacement` | New VM, new external IP, and the script runs on the fresh boot |
| Switch to `metadata = { startup-script = ... }` | `~` update in place | Same VM, same IP |
| Edit the script while using the `metadata` map | `~` update in place | Same VM, and the new script **does not run until the next boot** |

Evidence: after the in-place apply, the journal still showed only the previous boot's run:

```text
Nov 25 10:44:32 vm-web-01 google_metadata_script_runner[1167]: Starting startup scripts ...
```

**Trade-off:** `metadata_startup_script` guarantees the new script runs, but it destroys the VM. The `metadata` map keeps the VM, but the change waits for a reboot. This is the immutable-vs-mutable infrastructure choice: in production you'd usually bake software into an image and replace VMs through a managed instance group, rather than mutate them.

## Troubleshooting

### curl refused, nginx missing: Windows line endings

- **Symptom:** `curl: (7) Failed to connect ... Could not connect to server`, failing fast. The firewall was fine; nothing was listening on port 80.
- **Diagnosis:** the journal showed `cannot execute: required file not found` and `exit status 127`. The script in metadata had `^M$` at the end of every line (`cat -A`).
- **Cause:** Git on Windows (`core.autocrlf=true`) checked `startup.sh` out with CRLF line endings, and `file()` sent them to the VM. Linux looked for an interpreter called `bash\r`.
- **Fix:** a root `.gitattributes` with `*.sh text eol=lf`, then re-checkout the file.
- **Lesson:** `Finished running startup scripts` appears even when the script fails. Look for `exit status 0`.

### `connectex: An attempt was made to access a socket in a way forbidden by its access permissions`

The same error as Lab 01, for a new reason: **each Terraform folder downloads its own copy** of `terraform-provider-google_*.exe`, and Windows treated the new copy as an unknown program. Re-running worked. For a permanent fix, set `TF_PLUGIN_CACHE_DIR` so every lab shares one provider binary.

## Clean up

```powershell
terraform destroy
gcloud compute instances list        # Listed 0 items.
gcloud compute firewall-rules list   # only the default-allow-icmp/internal rules remain
gcloud iam service-accounts list     # no vm-web-sa
```
