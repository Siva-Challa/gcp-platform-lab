# gcp-platform-lab

Hands-on Google Cloud labs, each built three ways (**console → gcloud → Terraform**) with break-it drills, troubleshooting notes and AWS comparisons.

## Why this repo

I'm a DevOps / Platform Engineer with 7+ years on AWS. I'd rather learn a new cloud by building and breaking things than by watching 40 hours of tutorials, so this repo is how I'm learning GCP.

For each service I:

1. **Click it together in the console** to see every setting,
2. **Rebuild it with gcloud** to learn the APIs and their defaults,
3. **Write it in Terraform** the way I would at work,
4. **Break it on purpose** and record what happened, and
5. **Compare it with AWS**, because that's where most of my intuition comes from.

## Labs

| # | Lab | What it covers | Console | gcloud | Terraform |
|---|---|---|:---:|:---:|:---:|
| 01 | [IAM](01-iam/) | Custom roles, IAM bindings, role soft-delete and undelete | [✅](01-iam/1-console.md) | [✅](01-iam/2-gcloud.md) | [✅](01-iam/3-terraform/) |
| 02 | [Compute Engine](02-compute-engine/) | Least-privilege service account, tag-based firewall rules, SSH through IAP, startup scripts | [✅](02-compute-engine/1-console.md) | [✅](02-compute-engine/2-gcloud.md) | [✅](02-compute-engine/3-terraform/) |
| 03 | [VPC networking](03-vpc/) | Custom-mode VPC, private VMs with no external IP, Cloud NAT, Private Google Access, firewall priority | [✅](03-vpc/1-console.md) | [✅](03-vpc/2-gcloud.md) | [✅](03-vpc/3-terraform/) |

### Roadmap

| # | Lab | Status |
|---|---|---|
| 04 | Cloud Storage + Terraform remote state (GCS backend) | 🔜 Next |
| 05 | GitHub Actions with **Workload Identity Federation** (keyless CI/CD) | Planned |
| 06 | Artifact Registry + Cloud Run | Planned |
| 07 | GKE with Workload Identity | Planned |
| 08 | Load balancing + managed instance groups | Planned |
| 09 | Secret Manager, Cloud Logging and Monitoring | Planned |

## Highlights

A few things the labs taught me that I'd point an interviewer to:

- **The default VPC is wide open:** SSH and RDP from anywhere, applied to every VM. A custom VPC starts with nothing but an implied deny. ([Lab 02](02-compute-engine/2-gcloud.md), [Lab 03](03-vpc/1-console.md))
- **A private VM still installs packages:** Cloud NAT is regional and has no appliance, unlike AWS's per-AZ NAT Gateway. I proved it by watching apt fail, then succeed, and by matching the VM's outbound IP to the NAT's. ([Lab 03](03-vpc/1-console.md))
- **Private Google Access reaches Google APIs without the internet:** a `401` instead of a timeout shows the network path is open and only auth is missing. ([Lab 03](03-vpc/1-console.md))
- **A Windows line-ending bug broke a VM's startup script.** Git's `autocrlf` turned `#!/bin/bash` into `#!/bin/bash\r`. Fixed with `.gitattributes`. ([Lab 02](02-compute-engine/3-terraform/))
- **Changing one Terraform argument can replace a VM:** `metadata_startup_script` forces replacement, while the `metadata` map updates in place. ([Lab 02](02-compute-engine/3-terraform/))
- **Creation order decided which VM got which IP,** so a hard-coded IP in a test silently pinged the wrong machine. ([Lab 03](03-vpc/3-terraform/))

## Repo layout

```text
NN-service/
├── 1-console.md      # click-through, with screenshots and drills
├── 2-gcloud.md       # the same build with gcloud commands
├── 3-terraform/      # the same build as code, with its own README
└── img/              # screenshots
```

## Running the Terraform safely

- Use **your own project**, and set a **budget alert** before you start.
- Each `3-terraform/` folder has a `terraform.tfvars.example`. Copy it to `terraform.tfvars` and set your project ID. (`*.tfvars`, state and plan files are gitignored.)
- Run `terraform plan -out=tfplan`, read the plan, then `terraform apply tfplan`.
- **Run `terraform destroy` when you're done.** The labs use small machines, but Cloud NAT and VMs bill by the hour.

## Tools

Terraform 1.16 · Google provider 8.x · gcloud CLI · Cloud Shell · Windows/PowerShell and bash

## Author

**Siva Challa**: DevOps / Platform Engineer, Melbourne. AWS Certified DevOps Engineer – Professional.
[LinkedIn](https://www.linkedin.com/in/sivapchalla) · [GitHub](https://github.com/Siva-Challa)
