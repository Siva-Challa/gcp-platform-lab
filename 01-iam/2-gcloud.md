# Lab 01: IAM with the gcloud CLI

The same IAM tasks as in the [console walkthrough](1-console.md), done with `gcloud`.

Commands are for **PowerShell** on Windows: lines continue with a backtick `` ` ``. In bash or Cloud Shell, use `\` and `PROJECT=...` instead.

```powershell
$PROJECT = "my-gcp-learning-513702"
```

## 1. Grant a principal a role on the project

This doesn't create a user; it adds a **binding** (principal + role) to the project's IAM policy.

```powershell
gcloud projects add-iam-policy-binding $PROJECT `
  --member="user:sample@example.com" `
  --role="roles/viewer"
```

## 2. Create a custom role

The role ID must be letters, numbers, underscores or periods (no spaces or hyphens).

```powershell
gcloud iam roles create sampleRole `
  --project=$PROJECT `
  --title="Sample Role" `
  --description="Start and stop VM instances" `
  --permissions="compute.instances.start,compute.instances.stop" `
  --stage="GA"
```

## 3. Assign the custom role to the principal

A custom role is referenced by its full path, not just its ID.

```powershell
gcloud projects add-iam-policy-binding $PROJECT `
  --member="user:sample@example.com" `
  --role="projects/$PROJECT/roles/sampleRole"
```

## Verify

```powershell
# The full project policy (includes service agents the console hides by default)
gcloud projects get-iam-policy $PROJECT --format=yaml

# Just the roles held by one principal
gcloud projects get-iam-policy $PROJECT `
  --flatten="bindings[].members" `
  --filter="bindings.members:user:sample@example.com" `
  --format="table(bindings.role)"

# What's inside the custom role
gcloud iam roles describe sampleRole --project=$PROJECT
```

## Clean up

```powershell
gcloud projects remove-iam-policy-binding $PROJECT `
  --member="user:sample@example.com" `
  --role="projects/$PROJECT/roles/sampleRole"

gcloud projects remove-iam-policy-binding $PROJECT `
  --member="user:sample@example.com" `
  --role="roles/viewer"

gcloud iam roles delete sampleRole --project=$PROJECT
```

> **TODO:** find out what happens to a deleted custom role. Can you undelete it, and when can the same role ID be reused?
