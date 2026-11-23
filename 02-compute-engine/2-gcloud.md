# Lab 02: Compute Engine with the gcloud CLI

> **Goal:** rebuild the [console walkthrough](1-console.md) using commands only: a least-privilege service account, firewall rules, an nginx VM built from a startup script, and SSH through IAP. Then break it on purpose, and clean up.

**Shell:** PowerShell on Windows. Variables use `$NAME = "value"`, and long commands continue with a backtick `` ` ``. In bash, use `NAME=value` and `\` instead.

---

## 0. Pre-flight checks

Confirm the active account and project before creating anything:

```powershell
gcloud auth list
gcloud config list
```

```text
[compute]
region = australia-southeast2
zone = australia-southeast2-a
[core]
account = <OWNER_ACCOUNT>
project = <PROJECT_ID>
```

## 1. Variables

```powershell
$P        = "<PROJECT_ID>"
$REGION   = "australia-southeast2"
$ZONE     = "australia-southeast2-a"
$VM       = "web-01"
$SA_NAME  = "vm-web-sa"
$SA_EMAIL = "$SA_NAME@$P.iam.gserviceaccount.com"

# Print them to check (they reset in every new terminal)
$P; $ZONE; $VM; $SA_EMAIL
```

## 2. Service account (least privilege)

Create an identity for the VM and give it one role: write logs.

```powershell
gcloud iam service-accounts create $SA_NAME --display-name="VM web server"

gcloud projects add-iam-policy-binding $P `
  --member="serviceAccount:$SA_EMAIL" `
  --role="roles/logging.logWriter"
```

`add-iam-policy-binding` prints the **whole** project policy, every principal and role. Don't screenshot it for a public repo. Check just the SA instead:

```powershell
gcloud projects get-iam-policy $P `
  --flatten="bindings[].members" `
  --filter="bindings.members:$SA_EMAIL" `
  --format="table(bindings.role)"
```

```text
ROLE
roles/logging.logWriter
```

## 3. Firewall rules

**HTTP:**

```powershell
gcloud compute firewall-rules create compute-lab `
  --network=default `
  --allow="tcp:80,tcp:443" `
  --source-ranges=0.0.0.0/0 `
  --description="Allow HTTP and HTTPS"
```

![Creating the compute-lab firewall rule](img/firewall-create-compute-lab.png)

> **Improvement:** this rule has no target tag, so it applies to **every VM** in the network, and 443 isn't used. A tighter version adds `--target-tags=web` and allows only `tcp:80`.

**SSH through IAP only:**

```powershell
gcloud compute firewall-rules create allow-ssh-iap `
  --network=default `
  --direction=INGRESS `
  --allow=tcp:22 `
  --source-ranges=35.235.240.0/20 `
  --target-tags=web `
  --description="SSH only via IAP TCP forwarding"
```

`35.235.240.0/20` is the range IAP connects **from** ([Google docs](https://cloud.google.com/iap/docs/using-tcp-forwarding)). Port 22 is open to IAP, not to the internet.

## 4. Startup script

`startup.sh` is kept in this folder and passed to the VM as metadata:

```bash
#!/bin/bash
# Runs as root on every boot, so no sudo needed
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y nginx
systemctl enable --now nginx
```

## 5. Create the VM

Run from the repo root:

```powershell
gcloud compute instances create $VM `
  --zone=$ZONE `
  --machine-type=e2-micro `
  --image-family=ubuntu-2404-lts-amd64 `
  --image-project=ubuntu-os-cloud `
  --service-account=$SA_EMAIL `
  --scopes=cloud-platform `
  --tags=web `
  --metadata-from-file=startup-script=02-compute-engine\startup.sh
```

![VM created and running](img/vm-create.png)

| Flag | Why |
|---|---|
| `--image-project=ubuntu-os-cloud` | Public images live in the publisher's project. Without this flag, gcloud looks in **your** project and fails with "not found". |
| `--service-account`, `--scopes=cloud-platform` | Run as `vm-web-sa`, not the default Compute SA (which has **Editor**). Scopes are left wide, and IAM does the restricting. |
| `--tags=web` | Makes the tagged firewall rules apply to this VM |
| `--metadata-from-file` | Reads the script from the file. `--metadata startup-script=./startup.sh` would set the script to the literal text `./startup.sh`. |

## 6. Verify

**Status and external IP only:**

```powershell
gcloud compute instances describe $VM --zone=$ZONE `
  --format="value(status, networkInterfaces[0].accessConfigs[0].natIP)"
```

```text
RUNNING  <EXTERNAL_IP>
```

**HTTP from my PC.** Use `curl.exe`, because `curl` in PowerShell is an alias for `Invoke-WebRequest`:

```powershell
$IP = "<EXTERNAL_IP>"
curl.exe -I "http://$IP"
```

**On the VM**, after `gcloud compute ssh $VM --zone=$ZONE --tunnel-through-iap`:

```bash
systemctl status nginx
curl -I localhost
sudo journalctl -u google-startup-scripts.service --no-pager | tail -20
curl -s -H "Metadata-Flavor: Google" \
  http://metadata.google.internal/computeMetadata/v1/instance/service-accounts/default/email; echo
```

![nginx status and curl on the VM](img/vm-nginx-status.png)
![Startup script journal and metadata server](img/vm-journal-metadata.png)

| Check | Result | Proves |
|---|---|---|
| `systemctl status nginx` | `active (running)`, `enabled` | nginx is running now and will start again after a reboot |
| `curl -I localhost` | `200 OK`, `nginx/1.24.0 (Ubuntu)` | nginx serves pages on the VM |
| `journalctl` | `startup-script exit status 0` → `Finished running startup scripts` | `--metadata-from-file` worked and the script succeeded |
| Metadata server | `vm-web-sa@<PROJECT_ID>.iam.gserviceaccount.com` | The VM runs as the least-privilege SA, not the default one |

---

## 7. Break-it drills

### Drill 1: SSH without IAP

The default VPC includes `default-allow-ssh` (port 22 from `0.0.0.0/0`) and `default-allow-rdp` (port 3389 from `0.0.0.0/0`), and they apply to **every VM**.

| Step | Expected | Actual |
|---|---|---|
| `gcloud compute ssh $VM` (no IAP), defaults still in place | Connects | ✅ Connected directly from `<MY_HOME_IP>` |
| Create `allow-ssh-iap`, then `gcloud compute firewall-rules delete default-allow-ssh default-allow-rdp` | — | Rules deleted |
| `gcloud compute ssh $VM` (no IAP) | Times out | ✅ Timed out |
| `gcloud compute ssh $VM --tunnel-through-iap` | Connects | ✅ Connected |

Proof from `last -n 3 -i` on the VM:

```text
spani   pts/0   35.235.244.144   Sun Nov 22 11:03   still logged in   ← through IAP
spani   pts/0   <MY_HOME_IP>     Sun Nov 22 10:20 - 10:54            ← direct, before the change
reboot  system boot  0.0.0.0     Sun Nov 22 10:07   still running
```

`35.235.244.144` is inside `35.235.240.0/20`, so the VM now only ever sees Google's IAP proxy.

### Drill 2: HTTP firewall rule

| Step | Expected | Actual |
|---|---|---|
| `curl.exe -I --max-time 5 "http://$IP"` | 200 | ✅ `200 OK`, `nginx/1.24.0` |
| VM tags: `describe --format="value(tags.items)"` | Only `web`, so `default-allow-http` (tag `http-server`) doesn't apply | ✅ `web` |
| `gcloud compute firewall-rules update compute-lab --disabled` | — | Updated |
| Curl again | Time out, not refused | ✅ `curl: (28) Connection timed out after 5005 milliseconds` |
| `gcloud compute firewall-rules update compute-lab --no-disabled` | — | Updated |
| Curl again | 200 | ✅ `200 OK` |

![HTTP drill: baseline and disable](img/http-drill-1.png)
![HTTP drill: timeout and restore](img/http-drill-2.png)

**Timed out, not refused:** GCP firewalls silently drop blocked packets, so the client waits until it gives up. "Connection refused" would mean the packet reached the VM and nothing was listening.

---

## 8. Clean up

Order matters: remove the IAM binding **before** deleting the SA, or the policy keeps a `deleted:serviceAccount:...` entry.

```powershell
gcloud compute instances delete $VM --zone=$ZONE
gcloud compute firewall-rules delete compute-lab allow-ssh-iap default-allow-http
gcloud projects remove-iam-policy-binding $P `
  --member="serviceAccount:$SA_EMAIL" `
  --role="roles/logging.logWriter"
gcloud iam service-accounts delete $SA_EMAIL
```

Check:

```powershell
gcloud compute instances list
gcloud compute disks list
gcloud compute firewall-rules list `
  --format="table(name, sourceRanges.list(), allowed[].map().firewall_rule().list(), targetTags.list())"
gcloud iam service-accounts list
```

```text
Listed 0 items.
Listed 0 items.
NAME                    SOURCE_RANGES  ALLOW                         TARGET_TAGS
default-allow-icmp      0.0.0.0/0      icmp
default-allow-internal  10.128.0.0/9   tcp:0-65535,udp:0-65535,icmp
DISPLAY NAME                            EMAIL
Compute Engine default service account  <PROJECT_NUMBER>-compute@developer.gserviceaccount.com
```

> `default-allow-ssh` and `default-allow-rdp` were deleted in Drill 1 and are not restored. The default Compute SA is created by Google and left in place.

---

## What surprised me

- **The default VPC is wide open:** SSH (22) and RDP (3389) from anywhere, applied to every VM. My SSH worked without IAP until I deleted those rules.
- **gcloud puts SSH keys in project metadata:** the first `gcloud compute ssh` generated a key and added it to the **project**, so every VM in the project trusts it. OS Login (access through IAM) is the tighter option.
- **`--image-project` is required for public images:** without it, the error says the image "was not found" in my own project.
- **`--metadata` vs `--metadata-from-file`:** the first takes literal text, so a file path silently becomes the script.
- **`curl` in PowerShell isn't curl:** use `curl.exe`.
- **Firewall changes are almost instant:** disable and re-enable both took effect within seconds, much faster than the IAM changes in Lab 01.
- **The startup script runs as root:** `sudo` in it is redundant.
- **Every VM can ask the metadata server who it is,** with no credentials needed.

## vs AWS

| GCP (gcloud) | AWS (CLI) | Notes |
|---|---|---|
| `gcloud compute instances create` | `aws ec2 run-instances` | |
| `--machine-type=e2-micro` | `--instance-type t3.micro` | |
| `--image-family` + `--image-project` | `--image-id` (AMI) | A family always resolves to the newest image |
| `--metadata-from-file=startup-script=...` | `--user-data file://...` | GCP runs it on **every** boot |
| `--service-account` + IAM role | `--iam-instance-profile` | Attaching an SA needs `iam.serviceAccounts.actAs` ≈ `iam:PassRole` |
| Firewall rule + `--tags` | Security group on the ENI | Rules belong to the VPC and pick VMs by tag |
| `gcloud compute ssh --tunnel-through-iap` | `aws ssm start-session` | IAP still needs port 22 open to Google's range; SSM needs no inbound port |
| Metadata server `metadata.google.internal` | IMDS `169.254.169.254` | GCP needs the `Metadata-Flavor: Google` header |
| Default VPC allows SSH and RDP from anywhere | Default security group allows no inbound from the internet | GCP's default network is more open |
