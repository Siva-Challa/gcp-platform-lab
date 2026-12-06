provider "google" {
  project = var.project_id
  region  = var.region
}

resource "google_compute_network" "lab-vpc" {
  project                 = var.project_id
  name                    = "lab-vpc"
  auto_create_subnetworks = false
}

resource "google_compute_subnetwork" "subnet-web" {
  name                     = "web-subnet"
  ip_cidr_range            = "10.10.0.0/24"
  region                   = var.region
  network                  = google_compute_network.lab-vpc.id
  private_ip_google_access = true
}

resource "google_compute_router" "lab-router" {
  name    = "lab-router"
  region  = google_compute_subnetwork.subnet-web.region
  network = google_compute_network.lab-vpc.id

}

resource "google_compute_router_nat" "lab-nat" {
  name                               = "lab-nat"
  router                             = google_compute_router.lab-router.name
  region                             = google_compute_router.lab-router.region
  nat_ip_allocate_option             = "AUTO_ONLY"
  source_subnetwork_ip_ranges_to_nat = "ALL_SUBNETWORKS_ALL_IP_RANGES"

}

resource "google_compute_firewall" "lab-vpc-allow-internal" {
  project = var.project_id
  name    = "lab-vpc-allow-internal"
  network = google_compute_network.lab-vpc.id

  allow {
    protocol = "tcp"

  }

  allow {
    protocol = "icmp"

  }
  source_ranges = ["10.10.0.0/24"]
  target_tags   = ["web"]
}

resource "google_compute_firewall" "lab-vpc-allow-ssh-iap" {
  project = var.project_id
  name    = "lab-vpc-allow-ssh-iap"
  network = google_compute_network.lab-vpc.id

  allow {
    protocol = "tcp"
    ports    = ["22"]
  }

  source_ranges = ["35.235.240.0/20"]
  target_tags   = ["web"]
}


data "google_service_account" "service_account" {
  account_id = "vm-web-sa"
}

resource "google_project_iam_member" "vm_log_writer" {
  project = var.project_id
  role    = "roles/logging.logWriter"
  member  = data.google_service_account.service_account.member
}

data "google_compute_image" "my_image" {
  family  = "ubuntu-2404-lts-amd64"
  project = "ubuntu-os-cloud"
}

resource "google_compute_instance" "private-01" {
  name         = "private-01"
  zone         = "australia-southeast2-a"
  machine_type = "e2-micro"

  boot_disk {
    initialize_params {
      image = data.google_compute_image.my_image.self_link
    }
  }

  network_interface {
    network    = google_compute_network.lab-vpc.id
    subnetwork = google_compute_subnetwork.subnet-web.id
  }

  tags = ["web"]

  metadata = { startup-script = file("${path.module}/../startup.sh") }

  service_account {
    email = data.google_service_account.service_account.email

    scopes = ["cloud-platform"]
  }
  depends_on = [google_compute_router_nat.lab-nat]
}

resource "google_compute_instance" "private-02" {
  name         = "private-02"
  zone         = "australia-southeast2-a"
  machine_type = "e2-micro"

  boot_disk {
    initialize_params {
      image = data.google_compute_image.my_image.self_link
    }
  }

  network_interface {
    network    = google_compute_network.lab-vpc.id
    subnetwork = google_compute_subnetwork.subnet-web.id
  }

  tags = ["web"]

  service_account {
    email  = data.google_service_account.service_account.email
    scopes = ["cloud-platform"]
  }

}