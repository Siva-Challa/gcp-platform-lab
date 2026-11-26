provider "google" {
  project = var.project_id
  region  = var.region
}

resource "google_service_account" "service_account" {
  account_id   = "vm-web-sa"
  display_name = "VM web server"
}



resource "google_compute_firewall" "vm_firewall" {
  name        = "vm-web-firewall"
  network     = "default"
  project     = var.project_id
  description = "Allow HTTP traffic to VM web server"

  allow {
    protocol = "tcp"
    ports    = ["80"]
  }

  source_ranges = ["0.0.0.0/0"]
  target_tags   = ["web"]
}

resource "google_project_iam_member" "vm_iam_member" {
  project = var.project_id
  role    = "roles/logging.logWriter"
  member  = "serviceAccount:${google_service_account.service_account.email}"
}

data "google_compute_image" "my_image" {
  family  = "ubuntu-2404-lts-amd64"
  project = "ubuntu-os-cloud"
}
resource "google_compute_firewall" "allow_ssh_iap" {
  name        = "vm-web-firewall-ssh"
  network     = "default"
  project     = var.project_id
  description = "Allow SSH traffic to VM web server"

  allow {
    protocol = "tcp"
    ports    = ["22"]
  }
  source_ranges = ["35.235.240.0/20"]
  target_tags   = ["web"]
}

resource "google_compute_instance" "web_server" {
  name         = "vm-web-01"
  zone         = "australia-southeast2-a"
  machine_type = "e2-micro"
  // min_cpu_platform = "AMD Milan"


  boot_disk {
    initialize_params {
      image = data.google_compute_image.my_image.self_link
    }
  }

  // Local SSD disk
  # scratch_disk {
  #   interface = "NVME"
  # }

  network_interface {
    network = "default"

    access_config {
      // Ephemeral public IP
    }
  }

  tags = ["web"]

  metadata = { startup-script = file("${path.module}/../startup.sh") }
  //metadata_startup_script = file("${path.module}/../startup.sh")

  service_account {
    # Google recommends custom service accounts that have cloud-platform scope and permissions granted via IAM Roles.
    email  = google_service_account.service_account.email
    scopes = ["cloud-platform"]
  }
}