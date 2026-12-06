# Lab 01: IAM with the gcloud CLI

The same IAM tasks as in the [console walkthrough](1-console.md), done with `gcloud`.

I ran these in **Cloud Shell** (bash), where lines continue with `\`. In Windows PowerShell, use a backtick `` ` `` instead and set the variable with `$P = "..."`.

```bash
P=my-gcp-learning-513702
```

## 1. Grant a principal a role on the project

This doesn't create a user; it adds a **binding** (principal + role) to the project's IAM policy.

```bash
gcloud projects add-iam-policy-binding $P \
  --member="user:second-account@example.com" \
  --role="roles/viewer"
```

gcloud prints the whole updated policy:

![Policy after adding a Viewer binding](01-iam/img/image-4.png)

> **Gotcha:** the principal must be a real Google account. With an address that isn't one, the command fails with `INVALID_ARGUMENT: User ... does not exist`.

## 2. Create a custom role

The role ID must be letters, numbers, underscores or periods (no spaces or hyphens).

```bash
gcloud iam roles create SivaRole \
  --project=$P \
  --title="SivaRole" \
  --description="role for Siva" \
  --permissions="compute.instances.start,compute.instances.stop" \
  --stage="GA"
```

![Custom role created](01-iam/img/image-8.png)

> **Title vs ID:** `gcloud` works with the role **ID**, not its title. A role I created in the console has the title `SampleRole` but the ID `CustomRole937` (the console generated it). `gcloud iam roles delete SampleRole` failed with `NOT_FOUND`. List both with:
>
> ```bash
> gcloud iam roles list --project=$P --format="table(name, title, deleted)"
> ```
>
> It's the same pattern as project name ("My GCP Learning") vs project ID (`my-gcp-learning-513702`): display names are for humans, IDs are what tools use.

## 3. Assign the custom role to a principal

A custom role is referenced by its full path, not just its ID.

```bash
gcloud projects add-iam-policy-binding $P \
  --member="user:second-account@example.com" \
  --role="projects/$P/roles/SivaRole"
```

## Verify

```bash
# The full project policy (includes service agents the console hides by default)
gcloud projects get-iam-policy $P --format=yaml

# Just the roles held by one principal
gcloud projects get-iam-policy $P \
  --flatten="bindings[].members" \
  --filter="bindings.members:user:second-account@example.com" \
  --format="table(bindings.role)"

# What's inside the custom role
gcloud iam roles describe SivaRole --project=$P
```

## Experiment: what happens when a custom role is deleted?

```bash
gcloud iam roles delete SivaRole --project=$P
gcloud iam roles describe SivaRole --project=$P
gcloud iam roles undelete SivaRole --project=$P
```

What I saw:

| Step | Result |
|---|---|
| `delete` | The role still exists, now with `deleted: true` (a **soft delete**) |
| `describe` | Still works on the deleted role, and shows `deleted: true` |
| `undelete` | The role is back; the `deleted` field is gone |
| `etag` | Changed at every step (`BwZfkNcIsig=` → `BwZfkOIlCuY=`). Any change gives a new etag, which stops two people overwriting each other's edits |

From the docs:

- A deleted role can be undeleted for **7 days**. After that, permanent deletion starts and can take up to about 30 more days.
- The role ID **can't be reused** until permanent deletion finishes (roughly 37 days in total). This catches out Terraform users who destroy and re-create a role with the same ID.
- While deleted, the role's bindings stay in the policy but are **inactive**, so principals lose those permissions straight away.

### Still to test: what happens to the bindings

In my first test nobody was bound to `SivaRole`, so deleting it couldn't affect anyone. Next run: bind it to a second account, delete it, check the policy, and use **Policy Troubleshooter** before and after undeleting.

> **Lesson from Policy Troubleshooter:** checking `compute.instances.start` against the **project** gives *"The specified permission is not applicable for the resource."* Every permission belongs to a resource type: `start` acts on a **VM instance**, not a project. Permissions are *granted* high up (the project) and inherited, but *checked* on the specific resource (the VM). To test at project level, use a permission that's checked there, such as `compute.instances.list`, or create a VM and test against it.

## Clean up

```bash
gcloud projects remove-iam-policy-binding $P \
  --member="user:second-account@example.com" \
  --role="projects/$P/roles/SivaRole"

gcloud projects remove-iam-policy-binding $P \
  --member="user:second-account@example.com" \
  --role="roles/viewer"

gcloud iam roles delete SivaRole --project=$P
```
