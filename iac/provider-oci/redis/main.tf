# ============================================================
# OCI Redis Cluster — Replaces GCP Memorystore (Valkey)
# ============================================================

resource "oci_redis_redis_cluster" "main" {
  compartment_id = var.oci_compartment_id
  display_name   = "${var.prefix}redis-cluster"
  node_count     = var.node_count
  node_memory_in_gbs = var.node_memory_in_gbs
  software_version   = "REDIS_7_0"
  subnet_id          = var.subnet_id

  freeform_tags = var.labels
}

# --- Variables ---
variable "oci_compartment_id" {
  type = string
}

variable "oci_region" {
  type = string
}

variable "prefix" {
  type = string
}

variable "subnet_id" {
  type = string
}

variable "node_count" {
  type    = number
  default = 3
}

variable "node_memory_in_gbs" {
  type    = number
  default = 4
}

variable "labels" {
  type    = map(string)
  default = {}
}

# --- Outputs ---
output "primary_endpoint" {
  value = oci_redis_redis_cluster.main.primary_endpoint_ip_address
}

output "primary_fqdn" {
  value = oci_redis_redis_cluster.main.primary_fqdn
}

output "cluster_id" {
  value = oci_redis_redis_cluster.main.id
}
