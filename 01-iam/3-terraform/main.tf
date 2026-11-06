provider "google" {
  project = var.project_id
  region  = var.region
}

resource "google_project_iam_custom_role" "gcp_custom_role_tf" {
  project     = var.project_id
  role_id     = "gcprole"
  title       = "gcprole"
  description = "gcp role from terraform"
  permissions = ["iam.roles.list", "compute.instances.get", "compute.instances.list", "compute.instances.start", "compute.instances.stop"]
}

resource "google_project_iam_member" "my_gcp_user_tf" {
  project = var.project_id
  role    = google_project_iam_custom_role.gcp_custom_role_tf.name
  member  = "user:spani999@gmail.com"
}