# ============================================================
# OCI Container Registry (OCIR) — Remote Repository Cache
# Replaces GCP Artifact Registry remote repository
# ============================================================

# Note: OCI doesn't have a direct equivalent of GCP's remote repository
# (pull-through cache for Docker Hub). Instead, we create a regular OCIR repo
# and the application layer handles pulling from Docker Hub.
resource "oci_artifacts_container_repository" "dockerhub_cache" {
  compartment_id = var.oci_compartment_id
  display_name   = "${var.prefix}docker-remote-repository"
  is_public      = false
}

# --- Variables ---
variable "prefix" {
  type = string
}

variable "oci_compartment_id" {
  type = string
}

# --- Outputs ---
output "dockerhub_remote_repository_url" {
  description = "OCIR registry URL for cached Docker Hub images"
  value       = oci_artifacts_container_repository.dockerhub_cache.display_name
}
