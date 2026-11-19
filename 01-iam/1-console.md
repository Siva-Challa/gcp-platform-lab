# Lab 01: IAM in the Google Cloud console

**Goal:** grant access to a project, create a custom role, and assign it to a principal, all by hand in the console before doing it with `gcloud` and Terraform.

## Authentication vs authorization

The two sound similar, but they answer different questions. Think of a flower garden:

| | Question | Garden analogy | In GCP |
|---|---|---|---|
| **Authentication** | *Who are you?* | The guard at the gate checks your ID | Google sign-in (a Google account or service account) |
| **Authorization** | *What are you allowed to do?* | Your pass says whether you may only look, or also pick flowers | **IAM** |

IAM is almost entirely about authorization: **who** (principal) can do **what** (role) on **which resource**.

## The IAM page

**IAM & Admin → IAM** shows every principal with access to the project and the roles they hold.

![IAM & Admin menu and the project's permissions](01-iam/img/image.png)

## 1. Grant a principal a role on the project

In GCP you don't create users in IAM. Users are existing Google accounts. You **grant a role** to a principal on a resource.

1. Click **Grant access**.
2. Under **New principals**, enter the user's email address.
3. Under **Assign roles**, choose a role (I used the basic **Viewer** role).
4. Click **Save**.

![Grant access panel: principal and role](01-iam/img/image-1.png)

> Basic roles (Owner, Editor, Viewer) cover every service in the project, so they're discouraged for real use. Prefer predefined or custom roles.

## 2. Create a custom role

When no predefined role fits, you can build your own from individual permissions.

1. Go to **IAM & Admin → Roles** and click **Create custom role**.

   ![Roles page: Create custom role](01-iam/img/image-2.png)

2. Fill in the **title**, **description**, **ID** and **role launch stage**, then click **Add permissions** and pick the permissions the role needs.

   ![Create role form with one permission added](01-iam/img/image-3.png)

3. Click **Create**.

## 3. Assign the custom role to a principal

1. On the IAM page, find the principal and click the **pencil** icon to edit their access.

   ![Edit access for an existing principal](01-iam/img/image-5.png)

2. Click **Add another role**, choose the custom role you created, and click **Save**.

   ![Add another role](01-iam/img/image-6.png)

The principal now has every permission in that role.

> **Note:** in GCP you never give permissions to a user directly; you always grant a role. For tens of users, grant the role to a **Google Group** once, then just add or remove people from the group.

## What I noticed

- **Inheritance:** some of my roles (Organization Administrator, Project Mover, Service Usage Admin) show an inheritance link to my organization. They're granted at the org level and flow down to the project.
- **Hidden service agents:** the console hides Google-managed service accounts unless you tick **Include Google-provided role grants**. `gcloud projects get-iam-policy` shows them by default.
- **"Writer" is Editor:** its description is "Full read and write access to view, create, update, and delete most GCP resources", the same as the basic Editor role.
