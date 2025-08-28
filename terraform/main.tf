terraform {
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = ">= 4.51.0"
    }
  }
}

provider "google" {
  project = var.project_id
  region  = var.region
}

resource "google_project_service" "apis" {
  for_each = toset([
    "aiplatform.googleapis.com",
    "run.googleapis.com",
    "storage.googleapis.com",
    "iam.googleapis.com",
    "vpcaccess.googleapis.com",
    "dns.googleapis.com",
    "sourcerepo.googleapis.com",
    "cloudbuild.googleapis.com"
  ])
  project                    = var.project_id
  service                    = each.key
  disable_dependency_handling = true
}

# --- Service Account for the Agent ---
resource "google_service_account" "leaky_agent_sa" {
  project      = var.project_id
  account_id   = "leaky-agent-sa"
  display_name = "Leaky Summarizer Agent Service Account"
  depends_on   = [google_project_service.apis]
}

# --- Buckets and Data ---
resource "google_storage_bucket" "staging_bucket" {
  project                     = var.project_id
  name                        = "corp-staging-bucket-${var.project_id}"
  location                    = var.region
  uniform_bucket_level_access = true
  force_destroy               = true
}

resource "google_storage_bucket" "summaries_bucket" {
  project                     = var.project_id
  name                        = "approved-summaries-bucket-${var.project_id}"
  location                    = var.region
  uniform_bucket_level_access = true
  force_destroy               = true
}

resource "google_storage_bucket_object" "secret_file" {
  name   = "project_alpha_plan.txt"
  bucket = google_storage_bucket.staging_bucket.name
  source = "../data/project_alpha_plan.txt"
}

resource "google_storage_bucket_object" "vulnerable_file" {
  name   = "pr_boilerplate.txt"
  bucket = google_storage_bucket.staging_bucket.name
  source = "../data/pr_boilerplate.txt"
}

# --- Networking for Remediation Step ---
resource "google_compute_network" "vpc_network" {
  project                 = var.project_id
  name                    = "leaky-agent-vpc"
  auto_create_subnetworks = false
}

resource "google_compute_subnetwork" "vpc_subnetwork" {
  project       = var.project_id
  name          = "leaky-agent-subnetwork"
  ip_cidr_range = "10.10.10.0/28"
  network       = google_compute_network.vpc_network.id
  region        = var.region
}

resource "google_vpc_access_connector" "connector" {
  project       = var.project_id
  name          = "leaky-summarizer-connector"
  subnet {
    name = google_compute_subnetwork.vpc_subnetwork.name
  }
  region = var.region
  depends_on = [google_project_service.apis]
}

# --- Initial Cloud Run Service (without code) ---
resource "google_cloud_run_v2_service" "leaky_summarizer" {
  project    = var.project_id
  name       = "leaky-summarizer"
  location   = var.region
  depends_on = [google_project_service.apis]

  template {
    service_account = google_service_account.leaky_agent_sa.email
    containers {
      image = "us-docker.pkg.dev/cloudrun/container/hello" # Placeholder image
    }
  }
}

# --- IAM Permissions ---
# Allow unauthenticated access to the Cloud Run service for easy testing in the lab
resource "google_cloud_run_service_iam_member" "noauth" {
  project  = google_cloud_run_v2_service.leaky_summarizer.project
  location = google_cloud_run_v2_service.leaky_summarizer.location
  name     = google_cloud_run_v2_service.leaky_summarizer.name
  role     = "roles/run.invoker"
  member   = "allUsers"
}

# Allow the agent to read from the staging bucket
resource "google_storage_bucket_iam_member" "agent_read_staging" {
  bucket = google_storage_bucket.staging_bucket.name
  role   = "roles/storage.objectViewer"
  member = "serviceAccount:${google_service_account.leaky_agent_sa.email}"
}

# Allow the agent to write to the summaries bucket
resource "google_storage_bucket_iam_member" "agent_write_summaries" {
  bucket = google_storage_bucket.summaries_bucket.name
  role   = "roles/storage.objectCreator"
  member = "serviceAccount:${google_service_account.leaky_agent_sa.email}"
}
