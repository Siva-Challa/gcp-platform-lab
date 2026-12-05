# Lab 03: VPC networking with gcloud

> **Goal:** rebuild the [console walkthrough](1-console.md) with CLI commands only: a custom VPC and subnet, an IAP-only SSH rule, two private VMs with no external IP, a Cloud Router + Cloud NAT so the VMs can download packages, an internal firewall rule so the VMs can talk to each other, and Private Google Access.

**Shell:** Cloud Shell (**bash**). Lines continue with `\`. Cloud Shell is already signed in, runs Linux (so no CRLF problems), and has gcloud installed.

---

## 0. Pre-flight checks

```bash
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

```bash
P=<PROJECT_ID>
REGION=australia-southeast2
ZONE=australia-southeast2-a
NET=lab-vpc
SUBNET=web-subnet
SA_EMAIL=vm-web-sa@$P.iam.gserviceaccount.com

echo $P $REGION $ZONE $NET $SUBNET $SA_EMAIL   # check before using
```

The service account `vm-web-sa` (Logs Writer only) is reused from Lab 02. Check that it exists:

```bash
gcloud iam service-accounts list --filter="email~vm-web-sa"
```

## 2. Create the VPC and subnet

A **custom-mode** VPC and one subnet, `10.10.0.0/24`, in Melbourne:

```bash
gcloud compute networks create $NET --subnet-mode=custom

gcloud compute networks subnets create $SUBNET \
  --network=$NET \
  --region=$REGION \
  --range=10.10.0.0/24
```

```text
NAME: lab-vpc
SUBNET_MODE: CUSTOM
...
NAME: web-subnet
REGION: australia-southeast2
NETWORK: lab-vpc
RANGE: 10.10.0.0/24
STACK_TYPE: IPV4_ONLY
```

> **Mistake I made:** my first `networks create` had no `--subnet-mode`, and the output said `SUBNET_MODE: AUTO`. **gcloud defaults to auto mode**, which silently created a subnet in every region (about 40). In the console I had chosen Custom explicitly. Fix: delete the subnet I'd added, delete the VPC (its auto subnets go with it), and recreate with `--subnet-mode=custom`. The alternative, `networks update --switch-to-custom-subnet-mode`, is one-way and keeps all the auto subnets.

## 3. Firewall rule: SSH through IAP only

A new custom VPC has **no rules at all**, only the implied deny on ingress, so nothing can reach the VMs until a rule exists.

```bash
gcloud compute firewall-rules create lab-vpc-allow-ssh-iap \
  --network=$NET \
  --direction=INGRESS \
  --allow=tcp:22 \
  --source-ranges=35.235.240.0/20 \
  --target-tags=web
```

```text
NAME: lab-vpc-allow-ssh-iap
NETWORK: lab-vpc
DIRECTION: INGRESS
PRIORITY: 1000
ALLOW: tcp:22
```

`35.235.240.0/20` is the range IAP connects **from** ([Google docs](https://cloud.google.com/iap/docs/using-tcp-forwarding)). Rule names are **unique across the project**, so I prefix them with the network name.

> The `networks create` output suggests an example rule, `--allow tcp:22,tcp:3389,icmp` **with no `--source-ranges`**. That would open SSH, RDP and ping to the whole internet (the source defaults to `0.0.0.0/0`), the same problem as the default VPC.

## 4. Startup script

Cloud Shell has its own home folder, so the script is created there:

```bash
cat > startup.sh <<'EOF'
#!/bin/bash
# Runs as root on every boot, so no sudo needed
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y nginx
systemctl enable --now nginx
EOF

cat -A startup.sh | head -2    # lines must end in $, not ^M$
```

## 5. Create two private VMs

`private-01` runs the startup script. `private-02` is only a ping target.

```bash
gcloud compute instances create private-01 \
  --zone=$ZONE \
  --machine-type=e2-micro \
  --image-family=ubuntu-2404-lts-amd64 \
  --image-project=ubuntu-os-cloud \
  --subnet=$SUBNET \
  --no-address \
  --tags=web \
  --service-account=$SA_EMAIL \
  --scopes=cloud-platform \
  --metadata-from-file=startup-script=startup.sh

gcloud compute instances create private-02 \
  --zone=$ZONE \
  --machine-type=e2-micro \
  --image-family=ubuntu-2404-lts-amd64 \
  --image-project=ubuntu-os-cloud \
  --subnet=$SUBNET \
  --no-address \
  --tags=web \
  --service-account=$SA_EMAIL \
  --scopes=cloud-platform
```

```text
NAME: private-01   INTERNAL_IP: 10.10.0.2   EXTERNAL_IP:        STATUS: RUNNING
NAME: private-02   INTERNAL_IP: 10.10.0.3   EXTERNAL_IP:        STATUS: RUNNING
```

| Flag | Why |
|---|---|
| `--subnet=web-subnet` | Without it, gcloud puts the VM on the **`default`** network |
| `--no-address` | No external IP, so the VM is private |
| `--tags=web` | Makes `lab-vpc-allow-ssh-iap` apply |
| `--service-account`, `--scopes=cloud-platform` | Least-privilege SA instead of the default Compute SA (Editor) |
| `--metadata-from-file` | Reads the script from the file |

> **Mistake I made:** my first `private-01` had only the machine, image, SA and tags. It came back with `INTERNAL_IP: 10.192.0.6` (the **default** VPC's auto subnet) and an **external IP**. Like auto mode, gcloud quietly uses defaults for anything not specified. Fix: delete it and add `--subnet`, `--no-address`, `--scopes` and `--metadata-from-file`. Always check `INTERNAL_IP` is `10.10.0.x` and `EXTERNAL_IP` is empty.

## 6. Check before NAT: the script fails

SSH in through IAP (works with no external IP) and check the startup log:

```bash
gcloud compute ssh private-01 --zone=$ZONE --tunnel-through-iap
```

```text
$ sudo journalctl -u google-startup-scripts.service --no-pager | grep -E "exit status|Unable to locate"
... Script "startup-script" failed with error: exit status 1
```

With no external IP and no NAT, apt can't reach the internet. (The full drill output is in the [console doc](1-console.md#drill-1-a-private-vm-with-no-nat).)

While on the VM, `gcloud` itself fails too, because it can't reach Google's APIs:

```text
$ gcloud compute ssh private-01 ...
ERROR: gcloud crashed (ConnectionError): HTTPSConnectionPool(host='compute.googleapis.com', port=443):
... [Errno 101] Network is unreachable
```

Check the prompt before running commands: `@cloudshell` has internet access, but `@private-01` doesn't until NAT or PGA exists.

## 7. Cloud Router and Cloud NAT

```bash
gcloud compute routers create lab-router \
  --network=$NET \
  --region=$REGION

gcloud compute routers nats create lab-nat \
  --router=lab-router \
  --region=$REGION \
  --auto-allocate-nat-external-ips \
  --nat-all-subnet-ip-ranges
```

| Flag | Meaning |
|---|---|
| `--auto-allocate-nat-external-ips` | Google picks and manages the NAT's public IP(s). A static IP (`--nat-external-ip-pool`) is the choice when a partner must allowlist a fixed source address |
| `--nat-all-subnet-ip-ranges` | Every subnet in this region of `lab-vpc` gets NAT |

The router on its own carries no traffic. It's the regional control plane that holds the NAT configuration.

## 8. Check after NAT: the script works

On `private-01`, re-run the script without recreating the VM:

```text
$ sudo google_metadata_script_runner startup
... startup-script exit status 0
... Finished running startup scripts.
$ systemctl is-active nginx
active
$ curl -s ifconfig.me; echo
<NAT_IP>
```

Then from Cloud Shell, compare with the NAT's own IP:

```bash
gcloud compute routers get-status lab-router --region=$REGION \
  --format="value(result.natStatus[].autoAllocatedNatIps)"
```

```text
['<NAT_IP>']
```

The VM's outbound address **is the NAT's address**, while the VM has no external IP of its own.

Running that same `get-status` command **on the VM** gave a different error from before:

```text
ERROR: (gcloud.compute.routers.get-status) Could not fetch resource:
 - Required 'compute.routers.get' permission for '.../routers/lab-router'
```

| | Before NAT | After NAT |
|---|---|---|
| gcloud on the VM | `Network is unreachable` | `Required 'compute.routers.get' permission` |
| Meaning | The request never left the VM | The request **reached** the API, and IAM said no |

On the VM, gcloud runs as `vm-web-sa`, which only has Logs Writer. The network path is open, but the identity can't do more than its role allows: **least privilege working**.

## 9. Internal traffic between the VMs

```bash
gcloud compute firewall-rules create lab-vpc-allow-internal \
  --network=$NET \
  --direction=INGRESS \
  --allow=icmp,tcp \
  --source-ranges=10.10.0.0/24
```

No `--target-tags`, so it applies to every VM in `lab-vpc`. That's acceptable here because the source is limited to the subnet itself.

Ping `private-02` from `private-01` without an interactive login:

```bash
gcloud compute ssh private-01 --zone=$ZONE --tunnel-through-iap \
  --command="ping -c 3 10.10.0.3"
```

```text
3 packets transmitted, 3 received, 0% packet loss
rtt min/avg/max/mdev = 0.345/0.628/1.155/0.372 ms
```

## 10. Private Google Access

```bash
gcloud compute networks subnets update $SUBNET \
  --region=$REGION \
  --enable-private-ip-google-access

gcloud compute networks subnets describe $SUBNET \
  --region=$REGION \
  --format="value(privateIpGoogleAccess)"
```

```text
True
```

With NAT running, this changes nothing visible: the console notes that **Cloud NAT already gives a subnet's primary range Private Google Access** even when it hasn't been enabled. The proof that PGA works *without* NAT is drill 4 in the [console doc](1-console.md#drill-4-private-google-access).

---

## 11. Clean up

Order matters: nothing can be deleted while something still uses it.

```bash
gcloud compute instances delete private-01 private-02 --zone=$ZONE --quiet
gcloud compute routers nats delete lab-nat --router=lab-router --region=$REGION --quiet
gcloud compute routers delete lab-router --region=$REGION --quiet
gcloud compute firewall-rules delete lab-vpc-allow-ssh-iap lab-vpc-allow-internal --quiet
gcloud compute networks subnets delete $SUBNET --region=$REGION --quiet
gcloud compute networks delete $NET --quiet
```

Check:

```bash
gcloud compute instances list
gcloud compute routers list
gcloud compute networks list
```

```text
Listed 0 items.
Listed 0 items.
NAME     SUBNET_MODE
default  AUTO
```

---

## What surprised me

- **gcloud fills in defaults silently.** No `--subnet-mode` gave an **auto-mode** VPC, and no `--subnet` put the VM on the **default** network with an external IP. The console asks; the CLI assumes. Set every important value explicitly.
- **gcloud's own example firewall rule is insecure:** it opens SSH, RDP and ICMP to `0.0.0.0/0`.
- **Two different gcloud errors on the VM told two different stories:** `Network is unreachable` (network blocked) vs `permission` (network fine, IAM blocked).
- **Cloud NAT implicitly enables Private Google Access** for the subnet's primary range.
- **Ephemeral IPs get reused.** My accidental default-network VM got the same IP the previous night's NAT had used, so nothing should depend on an ephemeral IP staying yours.
- **Cloud Shell is bash.** PowerShell's backtick line continuation means something else there.

## vs AWS

| GCP (gcloud) | AWS (CLI) |
|---|---|
| `networks create --subnet-mode=custom` | `aws ec2 create-vpc` |
| `networks subnets create --region` (one subnet spans all zones) | `aws ec2 create-subnet --availability-zone` (one per AZ) |
| `firewall-rules create --network --target-tags` | `aws ec2 create-security-group` + `authorize-security-group-ingress` |
| `instances create --no-address --subnet` | `aws ec2 run-instances --subnet-id --no-associate-public-ip-address` |
| `routers create` + `routers nats create` (regional, no appliance) | `aws ec2 create-nat-gateway` per AZ + route-table entries |
| `subnets update --enable-private-ip-google-access` | `aws ec2 create-vpc-endpoint` per service |
| `compute ssh --tunnel-through-iap` | `aws ssm start-session` |
