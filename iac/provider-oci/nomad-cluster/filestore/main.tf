# ============================================================
# OCI File Storage (NFS) — Replaces GCP Filestore
# ============================================================

resource "oci_file_storage_file_system" "shared_store" {
  compartment_id      = var.oci_compartment_id
  availability_domain = var.oci_availability_domain
  display_name        = var.name

  freeform_tags = var.labels
}

resource "oci_file_storage_mount_target" "shared_store" {
  compartment_id      = var.oci_compartment_id
  availability_domain = var.oci_availability_domain
  subnet_id           = var.subnet_id
  display_name        = "${var.name}-mount"

  freeform_tags = var.labels
}

resource "oci_file_storage_export_set" "shared_store" {
  mount_target_id = oci_file_storage_mount_target.shared_store.id
  display_name    = "${var.name}-export-set"
}

resource "oci_file_storage_export" "shared_store" {
  export_set_id  = oci_file_storage_export_set.shared_store.id
  file_system_id = oci_file_storage_file_system.shared_store.id
  path           = "/store"

  export_options {
    source                         = "0.0.0.0/0"
    access                         = "READ_WRITE"
    identity_squash                = "NONE"
    require_privileged_source_port = false
  }
}

# --- Variables ---
variable "oci_compartment_id" {
  type = string
}

variable "oci_availability_domain" {
  type = string
}

variable "subnet_id" {
  type = string
}

variable "name" {
  type = string
}

variable "capacity_gb" {
  type    = number
  default = 1024
}

variable "labels" {
  type = map(string)
}

# --- Outputs ---
output "nfs_ip_address" {
  value = oci_file_storage_mount_target.shared_store.ip_address
}

output "file_system_id" {
  value = oci_file_storage_file_system.shared_store.id
}

output "export_path" {
  value = oci_file_storage_export.shared_store.path
}
