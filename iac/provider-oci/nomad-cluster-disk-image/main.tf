# ============================================================
# OCI Packer Disk Image — Replaces GCP Packer config
# Uses Packer's OCI builder to create custom images
# ============================================================
#
# Packer configuration is in main.pkr.hcl (create alongside this file)
#
# This Terraform creates the VCN/subnet needed for Packer to build images.
# The actual image building is done via Packer CLI.

terraform {
  required_version = ">= 1.5.0, < 1.6.0"

  backend "s3" {
    skip_region_validation      = true
    skip_credentials_validation = true
    skip_metadata_api_check     = true
    force_path_style            = true
    use_path_style              = true
  }

  required_providers {
    oci = {
      source  = "oracle/oci"
      version = "~> 6.0"
    }
  }
}

provider "oci" {
  region = var.oci_region
}

# Packer build VCN (isolated from main VCN)
resource "oci_core_vcn" "packer" {
  compartment_id = var.oci_compartment_id
  display_name   = "e2b-build-cluster-disk-image"
  cidr_blocks    = ["10.0.0.0/16"]
  dns_label      = "pkrvcn"
}

resource "oci_core_internet_gateway" "packer" {
  compartment_id = var.oci_compartment_id
  vcn_id         = oci_core_vcn.packer.id
  display_name   = "packer-igw"
  enabled        = true
}

resource "oci_core_route_table" "packer" {
  compartment_id = var.oci_compartment_id
  vcn_id         = oci_core_vcn.packer.id
  display_name   = "packer-rt"

  route_rules {
    network_entity_id = oci_core_internet_gateway.packer.id
    destination       = "0.0.0.0/0"
    destination_type  = "CIDR_BLOCK"
  }
}

resource "oci_core_subnet" "packer" {
  compartment_id             = var.oci_compartment_id
  vcn_id                     = oci_core_vcn.packer.id
  display_name               = "packer-subnet"
  cidr_block                 = "10.0.0.0/24"
  route_table_id             = oci_core_route_table.packer.id
  prohibit_public_ip_on_vnic = false
  dns_label                  = "pkr"
}

resource "oci_core_network_security_group" "packer" {
  compartment_id = var.oci_compartment_id
  vcn_id         = oci_core_vcn.packer.id
  display_name   = "packer-nsg"
}

resource "oci_core_network_security_group_security_rule" "packer_ssh" {
  network_security_group_id = oci_core_network_security_group.packer.id
  direction                 = "INGRESS"
  protocol                  = "6" # TCP
  source_type               = "CIDR_BLOCK"
  source                    = "0.0.0.0/0"

  tcp_options {
    destination_port_range {
      min = 22
      max = 22
    }
  }
}

resource "oci_core_network_security_group_security_rule" "packer_egress" {
  network_security_group_id = oci_core_network_security_group.packer.id
  direction                 = "EGRESS"
  protocol                  = "all"
  destination_type          = "CIDR_BLOCK"
  destination               = "0.0.0.0/0"
}

# --- Variables ---
variable "oci_compartment_id" {
  type = string
}

variable "oci_region" {
  type = string
}

variable "oci_availability_domain" {
  type = string
}

# --- Outputs ---
output "packer_subnet_id" {
  value = oci_core_subnet.packer.id
}

output "packer_nsg_id" {
  value = oci_core_network_security_group.packer.id
}
