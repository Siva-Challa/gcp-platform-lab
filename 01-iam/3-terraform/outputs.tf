output "role_name" {
  type  = string
  value = google_project_iam_custom_role.gcp_custom_role_tf.name
}