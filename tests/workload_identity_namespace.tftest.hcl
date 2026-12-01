mock_provider "google" {
  mock_data "google_project" {
    defaults = {
      number = "123456789012"
    }
  }
  mock_data "google_storage_project_service_account" {
    defaults = {
      member = "serviceAccount:service-123456789012@gs-project-accounts.iam.gserviceaccount.com"
    }
  }
  mock_data "google_container_cluster" {
    defaults = {
      enable_autopilot = true
    }
  }
}

mock_provider "google-beta" {}

variables {
  project_id            = "test-outpost-customer"
  region                = "us-central1"
  create_vpc_and_gke    = false
  existing_gke_name     = "test-outpost"
  existing_gke_location = "us-central1"
  bucket_viewers = {
    findings = ["serviceAccount:findings-reader@test-outpost-hosted.iam.gserviceaccount.com"]
  }
}

run "default_preserves_legacy_identity" {
  command = plan

  assert {
    condition     = endswith(local.ksa_principal, "/subject/ns/sierra/sa/relyance")
    error_message = "Existing installations must keep their identity by default."
  }
}

run "configured_namespace_applies_to_outpost_storage_roles" {
  command = plan

  variables {
    workload_identity_namespace = "inhost"
  }

  assert {
    condition = local.ksa_principal == join("", [
      "principal://iam.googleapis.com/projects/123456789012/locations/global/",
      "workloadIdentityPools/test-outpost-customer.svc.id.goog/subject/ns/inhost/sa/relyance",
    ])
    error_message = "The storage principal must match the namespace of the running Outpost workload."
  }

  assert {
    condition = (
      contains(google_storage_bucket_iam_binding.bucket_viewer_access["work"].members, local.ksa_principal) &&
      contains(google_storage_bucket_iam_binding.bucket_viewer_access["findings"].members, local.ksa_principal) &&
      local.admins_by_bucket["work"] == local.ksa_principal &&
      local.admins_by_bucket["findings"] == "" &&
      local.creators_by_bucket["findings"] == local.ksa_principal &&
      toset(split(",", local.viewers_by_bucket["findings"])) == toset([
        local.ksa_principal,
        "serviceAccount:findings-reader@test-outpost-hosted.iam.gserviceaccount.com",
      ])
    )
    error_message = "The new workload principal must get the existing scoped storage roles without displacing the hosted reader."
  }
}

run "reject_principal_path_in_namespace" {
  command = plan

  variables {
    workload_identity_namespace = "inhost/sa/other"
  }

  expect_failures = [var.workload_identity_namespace]
}
