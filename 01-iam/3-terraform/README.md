# Lab 01: IAM in Terraform

The same IAM setup as the [console](../1-console.md) and [gcloud](../2-gcloud.md) steps, built as code.

## What it builds

| Resource | What it does |
|---|---|
| `google_project_iam_custom_role` | A custom role `gcprole` with five permissions: list, get, start and stop VM instances, and list roles |
| `google_project_iam_member` | Grants that custom role to one user on the project |

It also tests what happens when a custom role is **destroyed and then re-created with the same ID**.

## How to run it

```powershell
cd 01-iam/3-terraform
gcloud auth application-default login   # once: credentials for Terraform

terraform init
terraform fmt
terraform validate
terraform plan -out=tfplan               # save the plan you reviewed...
terraform apply tfplan                   # ...and apply exactly that plan

terraform destroy                        # clean up when finished
```

Check the result outside Terraform:

```powershell
terraform output
gcloud iam roles describe gcprole --project=my-gcp-learning-513702
gcloud projects get-iam-policy my-gcp-learning-513702 --format=yaml
```

## What I learned

**"Known after apply."** In the plan, the member's `role` showed `(known after apply)`. The role's `name` is a *computed* attribute: Google's API sets it when the role is created, so Terraform can't know it during `plan`.

**Dependency order.** Because the member refers to `google_project_iam_custom_role.gcp_custom_role_tf.name`, Terraform creates the **role first, then the binding**. On `destroy` it works backwards: **binding first, then the role**, so a role is never deleted while still in use.

**IAM changes are slow.** The binding took about 10 seconds to create or destroy, while the role took 2–6 seconds. Changing a project IAM policy means reading the whole policy, editing it and writing it back with its `etag`, then waiting for the change to spread.

**The destroy and re-create experiment:**

| Step | Result |
|---|---|
| `terraform destroy` | Terraform reported "2 destroyed", but `gcloud iam roles list --show-deleted` still showed `gcprole` with `deleted: true`. It was **soft-deleted**, not removed |
| Re-apply with the same `role_id` | Succeeded. Terraform said "Creating…", but the provider **undeleted** the existing role rather than making a new one |
| `gcloud iam roles describe` | The `deleted` field had gone, and the `etag` had changed (`BwZflcPtKiU=` → `BwZflc37ygY=`) |

So for Terraform, "destroyed" means deleted through the API, not necessarily gone from the cloud. A deleted custom role ID stays reserved for weeks. The Google provider handles this by checking for a soft-deleted role with the same ID and undeleting it. Plain `gcloud iam roles create` with that ID would fail instead.

## Troubleshooting

**`connectex: An attempt was made to access a socket in a way forbidden by its access permissions`** on the first `apply`.

- This is a Windows networking error, not a Terraform or IAM one. The Google provider (a newly downloaded program) was blocked from reaching `oauth2.googleapis.com`.
- `plan` didn't show it because planning from empty state made no API calls.
- **Fix:** re-running the plan and apply worked. If it keeps happening, check that the firewall or antivirus isn't blocking `terraform-provider-google_*.exe`, and test the connection with `Test-NetConnection oauth2.googleapis.com -Port 443`.

## Clean up

Destroy the resources when you've finished, as a habit. IAM roles cost nothing, but VMs and clusters in later labs do.

```powershell
terraform destroy
```
