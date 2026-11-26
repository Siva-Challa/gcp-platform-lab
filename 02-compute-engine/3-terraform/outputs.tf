output "external_ip" {
  type  = string
  value = google_compute_instance.web_server.network_interface[0].access_config[0].nat_ip
}

output "sa_email" {
  type  = string
  value = google_service_account.service_account.email
}

output "ssh_command" {
  type        = string
  description = "SSH to the VM through IAP"
  value       = "gcloud compute ssh ${google_compute_instance.web_server.name} --zone=${google_compute_instance.web_server.zone} --tunnel-through-iap"
}