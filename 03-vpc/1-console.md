# Lab 03: VPC networking in the Google Cloud console

> **Goal:** build a **custom-mode VPC** with no default firewall rules, and run a **private VM with no external IP** that can still install packages through **Cloud NAT**, reach Google APIs through **Private Google Access**, and be reached only through **IAP**. Then break each piece on purpose.

## Architecture

```mermaid
flowchart LR
  user["👤 You (gcloud / browser)"]
  iap["IAP<br/>35.235.240.0/20"]
  internet(("Internet<br/>apt mirrors"))
  google(("Google APIs<br/>storage.googleapis.com"))

  subgraph vpc["lab-vpc (custom mode, global)"]
    subgraph subnet["web-subnet 10.10.0.0/24 · australia-southeast2 · PGA on"]
      vm1["private-01<br/>no external IP<br/>tag: web"]
      vm2["private-02<br/>no external IP<br/>tag: web"]
    end
    router["lab-router"] --- nat["lab-nat<br/>(Cloud NAT)"]
  end

  user -->|SSH| iap -->|"tcp:22 · allow-ssh-iap"| vm1
  vm1 <-->|"icmp/tcp · allow-internal"| vm2
  vm1 -->|outbound| nat --> internet
  vm1 -->|"Private Google Access"| google
```

**Legend used in the drills:** solid arrow with ✅ = allowed, dotted arrow with ❌ = blocked.

## Key concepts

| Concept | GCP | AWS |
|---|---|---|
| VPC scope | **Global**: one VPC spans every region | Regional |
| Subnet scope | **Regional**: one subnet covers every zone in its region | Zonal: one subnet per AZ |
| Way out to the internet | Built-in default route `0.0.0.0/0` → `default-internet-gateway`, nothing to create | Create and attach an Internet Gateway, then add a route |
| Implied firewall rules | Allow all **egress** and deny all **ingress**, priority **65535**, hidden and not deletable | Default SG: no inbound from the internet |
| Firewall rules | Stateful, belong to the **VPC**, pick VMs by **network tag** or service account | Security groups on the ENI, plus stateless NACLs on the subnet |
| NAT for private VMs | **Cloud NAT**: regional, software-defined, configured on a **Cloud Router**, no appliance | NAT Gateway: an appliance in one AZ, one per AZ for HA |
| Private access to provider APIs | **Private Google Access**, one switch per subnet | VPC gateway/interface endpoints |
| Auto vs custom mode | Auto creates a subnet in every region (`10.128.0.0/9`); custom starts empty | — |

## Build

### 1. VPC
**VPC network → Create VPC network**
- Name `lab-vpc`, subnet creation mode **Custom**
- Leave **all** the suggested firewall rules unticked, so the VPC starts with only the implied rules

### 2. Subnet
In the same form, or later under the VPC's **Subnets** tab:
- Name `web-subnet`, region **`australia-southeast2`**, IPv4 range **`10.10.0.0/24`**
- **Private Google Access: Off** (it's turned on in drill 4)

<!-- TODO screenshot: img/subnet-pga.png, the web-subnet row with Private Google Access -->

### 3. Firewall rule for IAP SSH
**VPC network → Firewall → Create firewall rule**
- Name `allow-ssh-iap`, **Network: `lab-vpc`** (the dropdown defaults to `default`, so check it)
- Ingress, allow, TCP **22**, source **`35.235.240.0/20`** (IAP's range), target tag **`web`**

<!-- TODO screenshot: img/firewall-lab-vpc.png, rules filtered to lab-vpc -->

### 4. Service account
`vm-web-sa` with **Logs Writer** only (IAM & Admin → Service Accounts).

### 5. Private VM
**Compute Engine → Create instance**

| Setting | Value |
|---|---|
| Name / zone | `private-01` / `australia-southeast2-a` |
| Machine type | **E2 → `e2-micro`** |
| Image | Ubuntu **24.04 LTS** minimal (x86/64) |
| Networking | Network tag **`web`**. Interface: `lab-vpc` / `web-subnet`, **External IPv4: None** |
| Security | Service account `vm-web-sa`, access scopes: **full access to all Cloud APIs** |
| Observability | **Untick** "Install Ops Agent" |
| Data protection | **No** snapshot schedule |
| Automation | Startup script: [`startup.sh`](startup.sh) |

> **Check "Equivalent code" before clicking Create.** My first attempt created a `c2-standard-4` (4 vCPU, 16 GB) in **Sydney** with an external IP, no tag, the default SA and no startup script. Reading the equivalent gcloud command caught every wrong setting in one place.

The checked command contained `--zone=australia-southeast2-a`, `--machine-type=e2-micro`, `subnet=web-subnet,no-address`, `--tags=web`, `--service-account=vm-web-sa@…`, `--scopes=…/cloud-platform`, an `ubuntu-minimal-2404-noble` image, and no `disk-resource-policy` or Ops Agent policy.

<!-- TODO screenshot: img/vm-no-external-ip.png, VM details showing External IP: None and tag web -->

---

## Break-it drills

### Drill 1: a private VM with no NAT

```mermaid
flowchart LR
  subgraph before["Before: no NAT"]
    a1["private-01<br/>no external IP"] -. "apt-get update<br/>❌ timed out" .-> i1(("Internet"))
  end
  subgraph after["After: Cloud NAT"]
    a2["private-01<br/>no external IP"] --> n2["lab-nat<br/>NAT_IP"] -->|"✅ apt works"| i2(("Internet"))
  end
```

**Before**: SSH in through IAP and read the startup script's log:

```text
$ sudo journalctl -u google-startup-scripts.service --no-pager | tail
... Cannot initiate the connection to ...archive.ubuntu.com:80 (2620:2d:...) - connect (101: Network is unreachable)
... Could not connect to security.ubuntu.com:80 (91.189.x.x), connection timed out
... E: Unable to locate package nginx
... Failed to enable unit: Unit file nginx.service does not exist.
... Script "startup-script" failed with error: exit status 1
... Finished running startup scripts
```

- **IPv6: `Network is unreachable`.** The subnet is IPv4-only, so the VM has no IPv6 route at all.
- **IPv4: `connection timed out`.** The default route exists, but with no external IP and no NAT, replies have no public address to come back to.

**Fix:** **Network services → Cloud NAT → Create**: `lab-nat`, network `lab-vpc`, region `australia-southeast2`, **new Cloud Router `lab-router`**, all subnets, automatic IPs.

<!-- TODO screenshot: img/cloud-nat.png, the lab-nat gateway page -->

**After**: re-run the script without recreating the VM:

```text
$ sudo google_metadata_script_runner startup
$ systemctl status nginx
     Active: active (running)
$ curl -I localhost
HTTP/1.1 200 OK
Server: nginx/1.24.0 (Ubuntu)
$ curl -s ifconfig.me; echo
<NAT_IP>
```

`ifconfig.me` returns the **NAT gateway's** address while the VM itself has no external IP, which shows the traffic is being translated by Cloud NAT.

| Step | Expected | Actual |
|---|---|---|
| Startup script, no NAT | apt fails | ✅ timed out / unreachable, `exit status 1` |
| Create Cloud NAT, re-run the script | nginx installs | ✅ `active (running)`, `200 OK` |
| Outbound IP from the VM | NAT's address | ✅ matches the IP on the `lab-nat` page |

### Drill 2: implied deny ingress

A second VM, `private-02` (`10.10.0.3`), in the same subnet, with no external IP.

```mermaid
flowchart LR
  subgraph before["Before: no internal rule"]
    b1["private-01"] -. "ping ❌<br/>implied deny ingress (65535)" .-> b2["private-02"]
  end
  subgraph after["After: allow-internal"]
    c1["private-01"] -->|"ping ✅<br/>lab-vpc-allow-internal (1000)"| c2["private-02"]
  end
```

```text
$ ping -c 3 10.10.0.3
3 packets transmitted, 0 received, 100% packet loss
```

Rule added: `lab-vpc-allow-internal`: network `lab-vpc`, ingress, **icmp + tcp**, source `10.10.0.0/24`, no target tag (applies to all VMs in the VPC, which is fine for traffic from inside the subnet).

```text
$ ping -c 3 10.10.0.3
3 packets transmitted, 3 received, 0% packet loss
rtt min/avg/max/mdev = 0.304/0.690/1.418/0.514 ms
```

| Step | Expected | Actual |
|---|---|---|
| Ping with no rule | Fails (implied deny) | ✅ 100% packet loss |
| Add `lab-vpc-allow-internal`, ping again | Works | ✅ 0% loss, ~0.3 ms |

### Drill 3: rule priority

```mermaid
flowchart LR
  deny["lab-vpc-deny-icmp<br/>DENY · priority 900"]
  allow["lab-vpc-allow-internal<br/>ALLOW · priority 1000"]
  d1["private-01"] -. "ping ❌" .-> d2["private-02"]
  deny ==>|"wins: lower number = higher priority"| d2
  allow -.->|overridden| d2
```

A deny rule at **priority 900** (`--action=DENY --rules=icmp`, source `10.10.0.0/24`), above the allow at 1000:

```text
$ ping -c 3 10.10.0.3
3 packets transmitted, 0 received, 100% packet loss      # deny at 900 in place
$ ping -c 3 10.10.0.3
3 packets transmitted, 3 received, 0% packet loss        # after deleting the deny rule
```

| Step | Expected | Actual |
|---|---|---|
| Add deny ICMP at 900 | Ping fails | ✅ 100% packet loss |
| Delete the deny rule | Ping works | ✅ 0% packet loss |

A **lower number is a higher priority**. At equal priority, deny wins over allow.

### Drill 4: Private Google Access

```mermaid
flowchart LR
  subgraph before["NAT deleted, PGA off"]
    e1["private-01"] -. "❌ timeout" .-> e2(("Internet"))
    e1 -. "❌ timeout" .-> e3(("Google APIs"))
  end
  subgraph after["PGA on (still no NAT)"]
    f1["private-01"] -. "❌ still blocked" .-> f2(("Internet"))
    f1 -->|"✅ 401: Google answered"| f3(("Google APIs"))
  end
```

With NAT deleted and PGA off:

```text
$ curl -s --max-time 8 ifconfig.me; echo "exit=$?"
exit=28
$ curl -sS --max-time 8 -o /dev/null -w "%{http_code}\n" https://storage.googleapis.com/storage/v1/b?project=<PROJECT_ID>
curl: (28) Connection timed out after 8002 milliseconds
000
```

Then **Private Google Access: On** for `web-subnet`:

```text
$ curl -s --max-time 8 ifconfig.me; echo "exit=$?"
exit=28
$ curl -sS --max-time 8 -o /dev/null -w "%{http_code}\n" https://storage.googleapis.com/storage/v1/b?project=<PROJECT_ID>
401
```

| Step | Internet (`ifconfig.me`) | Google API (`storage.googleapis.com`) |
|---|---|---|
| NAT deleted, PGA off | timeout | timeout (`000`) |
| PGA on | **still timeout** | **`401`**, reachable |

`401` is the good result: the test request carried no credentials, so Google answered "unauthorized". A **timeout** means the network blocked the request; **401/403** means the network works and only auth is missing. PGA opens a path **only to Google's APIs**, not to the internet.

---

## Troubleshooting

### IAP SSH fails with error 4003, "failed to connect to backend"
- **Cause:** `lab-vpc` had **no firewall rules**. My `allow-ssh-iap` rule had been created on the `default` network, because the console's network dropdown defaults to `default`.
- **Check:** `gcloud compute firewall-rules list --filter="network:lab-vpc"` returned nothing.
- **Fix:** recreate the rule on `lab-vpc`. Recreating it under the same name failed with `already exists`: **firewall rule names are unique across the whole project**, even though each rule belongs to one VPC. Since then I prefix rule names with the network name, e.g. `lab-vpc-allow-internal`.

### `ping: command not found`
The **minimal** Ubuntu image leaves out common tools. `sudo apt-get install -y iputils-ping`, done while NAT is still available.

### Commands fail in Cloud Shell with `command not found`
Cloud Shell runs **bash**, so lines continue with `\`. PowerShell's backtick `` ` `` means something different in bash and split each line into a separate command.

## What surprised me

- **Console defaults are expensive and noisy.** My first VM came out as a `c2-standard-4` in Sydney with an external IP. The console also pre-selected an **Ops Agent policy** (a separate resource that outlives the VM, and needs internet to install) and a **daily snapshot schedule** on the boot disk.
- **A new custom VPC is completely locked down:** zero rules, only the implied deny. Safer than the default VPC, which opens SSH and RDP to the world.
- **"Finished running startup scripts" appears even when the script fails.** Look for `exit status 0`.
- **apt tried IPv6 first,** and failed instantly with "Network is unreachable" before timing out on IPv4.
- **IAP SSH works with no external IP at all.** The VM never needs to be reachable from the internet.
- **Private Google Access returns a 401 rather than a timeout.** That's the difference between a network block and an auth problem.

## vs AWS

| Topic | GCP | AWS |
|---|---|---|
| Private subnet with outbound internet | Cloud NAT on a Cloud Router: regional, no appliance, one config for all zones | NAT Gateway per AZ, plus route-table entries |
| Reaching provider APIs privately | Private Google Access: one switch per subnet, covers most Google APIs | Gateway endpoints (S3, DynamoDB) and interface endpoints per service |
| SSH without a public IP | IAP TCP forwarding (port 22 open to Google's range only) | SSM Session Manager (no inbound port at all) |
| Firewall model | Stateful rules on the VPC, targeted by tag or SA; allow **and** deny with priorities | Stateful SGs (allow only) + stateless NACLs (allow/deny, numbered) |
| Default network | Default VPC allows SSH/RDP/ICMP from anywhere | Default SG allows no inbound from the internet |

## Clean up

Order matters: nothing can be deleted while something still uses it.

1. VMs `private-01`, `private-02`
2. Cloud NAT `lab-nat` (already deleted in drill 4), then Cloud Router `lab-router`
3. Firewall rules `allow-ssh-iap`, `lab-vpc-allow-internal`
4. Subnet `web-subnet`
5. VPC `lab-vpc`

```text
$ gcloud compute instances list
Listed 0 items.
$ gcloud compute networks subnets list --network=lab-vpc
Listed 0 items.
```
