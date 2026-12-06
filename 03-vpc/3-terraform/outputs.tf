output "ssh_command" {
  type        = string
  description = "SSH to the VM through IAP"
   value       = "gcloud compute ssh ${google_compute_instance.private-01.name} --zone=${google_compute_instance.private-01.zone} --tunnel-through-iap"
}

output "vm_private_ip" {
  type        = map(string)
  description = "Private IPs of the VMs"
  value       = {
    private_01 = google_compute_instance.private-01.network_interface[0].network_ip
    private_02 = google_compute_instance.private-02.network_interface[0].network_ip
  }
  
}

output "nat_name" {
  type        = string
  description = "Name of the NAT"
  value       = google_compute_router_nat.lab-nat.name
}