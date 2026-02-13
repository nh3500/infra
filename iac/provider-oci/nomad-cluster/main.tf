# ============================================================
# OCI Nomad Cluster — Main orchestration
# Replaces provider-gcp/nomad-cluster/main.tf
# ============================================================

locals {
  nfs_mount_path   = "/orchestrator/shared-store"
  nfs_mount_subdir = "chunks-cache"
  nfs_mount_opts   = "nfsvers=3,async,hard,nolock,noresvport,retrans=2,rsize=1048576,wsize=1048576,timeo=600"
}

# --- Consul gossip encryption ---
resource "random_id" "consul_gossip_encryption_key" {
  byte_length = 32
}

resource "random_uuid" "consul_dns_request_token" {}

# --- Network module ---
module "network" {
  source = "./network"

  environment = var.environment

  cloudflare_api_token = var.cloudflare_api_token

  oci_compartment_id = var.oci_compartment_id
  oci_region         = var.oci_region

  ingress_port              = var.ingress_port
  api_port                  = var.api_port
  docker_reverse_proxy_port = var.docker_reverse_proxy_port
  domain_name               = var.domain_name
  additional_domains        = var.additional_domains

  client_proxy_port        = var.edge_proxy_port
  client_proxy_health_port = var.edge_api_port

  nomad_port = var.nomad_port

  labels = var.labels
  prefix = var.prefix
}

# --- Filestore module ---
module "filestore" {
  source = "./filestore"

  count = var.filestore_cache_enabled ? 1 : 0

  oci_compartment_id      = var.oci_compartment_id
  oci_availability_domain = var.oci_availability_domain
  subnet_id               = module.network.private_subnet_id
  name                    = "${var.prefix}shared-disk-store"
  capacity_gb             = var.filestore_cache_capacity_gb

  labels = var.labels
}

# --- Source image (custom image built by Packer) ---
data "oci_core_images" "e2b_orch" {
  compartment_id = var.oci_compartment_id
  display_name   = "e2b-orch"
  sort_by        = "TIMECREATED"
  sort_order     = "DESC"

  filter {
    name   = "state"
    values = ["AVAILABLE"]
  }
}

locals {
  orch_image_id = length(data.oci_core_images.e2b_orch.images) > 0 ? data.oci_core_images.e2b_orch.images[0].id : ""
}
