# ============================================================
# OCI Networking — VCN, Subnets, NSGs, NAT, Internet Gateway
# Replaces provider-gcp/nomad-cluster/network/main.tf
# ============================================================

terraform {
  required_providers {
    cloudflare = {
      source  = "cloudflare/cloudflare"
      version = "4.19.0"
    }
    tls = {
      source  = "hashicorp/tls"
      version = "~> 4.0"
    }
  }
}

# --- VCN ---
resource "oci_core_vcn" "main" {
  compartment_id = var.oci_compartment_id
  display_name   = "${var.prefix}vcn"
  cidr_blocks    = [var.vcn_cidr]
  dns_label      = "e2bvcn"

  freeform_tags = var.labels
}

# --- Internet Gateway (public-facing) ---
resource "oci_core_internet_gateway" "main" {
  compartment_id = var.oci_compartment_id
  vcn_id         = oci_core_vcn.main.id
  display_name   = "${var.prefix}igw"
  enabled        = true

  freeform_tags = var.labels
}

# --- NAT Gateway (private subnet outbound) ---
resource "oci_core_nat_gateway" "main" {
  compartment_id = var.oci_compartment_id
  vcn_id         = oci_core_vcn.main.id
  display_name   = "${var.prefix}nat-gw"

  freeform_tags = var.labels
}

# --- Route Tables ---
resource "oci_core_route_table" "public" {
  compartment_id = var.oci_compartment_id
  vcn_id         = oci_core_vcn.main.id
  display_name   = "${var.prefix}public-rt"

  route_rules {
    network_entity_id = oci_core_internet_gateway.main.id
    destination       = "0.0.0.0/0"
    destination_type  = "CIDR_BLOCK"
  }

  freeform_tags = var.labels
}

resource "oci_core_route_table" "private" {
  compartment_id = var.oci_compartment_id
  vcn_id         = oci_core_vcn.main.id
  display_name   = "${var.prefix}private-rt"

  route_rules {
    network_entity_id = oci_core_nat_gateway.main.id
    destination       = "0.0.0.0/0"
    destination_type  = "CIDR_BLOCK"
  }

  freeform_tags = var.labels
}

# --- Network Security Groups ---
resource "oci_core_network_security_group" "cluster" {
  compartment_id = var.oci_compartment_id
  vcn_id         = oci_core_vcn.main.id
  display_name   = "${var.prefix}cluster-nsg"

  freeform_tags = var.labels
}

# Allow all internal traffic within the cluster NSG
resource "oci_core_network_security_group_security_rule" "cluster_internal_ingress" {
  network_security_group_id = oci_core_network_security_group.cluster.id
  direction                 = "INGRESS"
  protocol                  = "all"
  source_type               = "NETWORK_SECURITY_GROUP"
  source                    = oci_core_network_security_group.cluster.id
}

resource "oci_core_network_security_group_security_rule" "cluster_egress_all" {
  network_security_group_id = oci_core_network_security_group.cluster.id
  direction                 = "EGRESS"
  protocol                  = "all"
  destination_type          = "CIDR_BLOCK"
  destination               = "0.0.0.0/0"
}

# Allow SSH from bastion/IAP equivalent (OCI Cloud Shell)
resource "oci_core_network_security_group_security_rule" "cluster_ssh" {
  network_security_group_id = oci_core_network_security_group.cluster.id
  direction                 = "INGRESS"
  protocol                  = "6" # TCP
  source_type               = "CIDR_BLOCK"
  source                    = var.environment == "dev" ? "0.0.0.0/0" : var.vcn_cidr

  tcp_options {
    destination_port_range {
      min = 22
      max = 22
    }
  }
}

# Allow health check from LB subnet
resource "oci_core_network_security_group_security_rule" "cluster_health_check" {
  network_security_group_id = oci_core_network_security_group.cluster.id
  direction                 = "INGRESS"
  protocol                  = "6" # TCP
  source_type               = "CIDR_BLOCK"
  source                    = var.vcn_cidr

  tcp_options {
    destination_port_range {
      min = 1
      max = 65535
    }
  }
}

# NSG for Load Balancer
resource "oci_core_network_security_group" "lb" {
  compartment_id = var.oci_compartment_id
  vcn_id         = oci_core_vcn.main.id
  display_name   = "${var.prefix}lb-nsg"

  freeform_tags = var.labels
}

resource "oci_core_network_security_group_security_rule" "lb_ingress_https" {
  network_security_group_id = oci_core_network_security_group.lb.id
  direction                 = "INGRESS"
  protocol                  = "6" # TCP
  source_type               = "CIDR_BLOCK"
  source                    = "0.0.0.0/0"

  tcp_options {
    destination_port_range {
      min = 443
      max = 443
    }
  }
}

resource "oci_core_network_security_group_security_rule" "lb_egress_to_cluster" {
  network_security_group_id = oci_core_network_security_group.lb.id
  direction                 = "EGRESS"
  protocol                  = "all"
  destination_type          = "NETWORK_SECURITY_GROUP"
  destination               = oci_core_network_security_group.cluster.id
}

# --- Subnets ---
resource "oci_core_subnet" "public" {
  compartment_id             = var.oci_compartment_id
  vcn_id                     = oci_core_vcn.main.id
  display_name               = "${var.prefix}public-subnet"
  cidr_block                 = var.public_subnet_cidr
  route_table_id             = oci_core_route_table.public.id
  prohibit_public_ip_on_vnic = false
  dns_label                  = "pub"

  freeform_tags = var.labels
}

resource "oci_core_subnet" "private" {
  compartment_id             = var.oci_compartment_id
  vcn_id                     = oci_core_vcn.main.id
  display_name               = "${var.prefix}private-subnet"
  cidr_block                 = var.private_subnet_cidr
  route_table_id             = oci_core_route_table.private.id
  prohibit_public_ip_on_vnic = true
  dns_label                  = "priv"

  freeform_tags = var.labels
}
