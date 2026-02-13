# ============================================================
# Nomad Server (Control Plane) — OCI Instance Pool
# Replaces GCP google_compute_instance_group_manager for servers
# ============================================================

locals {
  server_pool_name = "${var.prefix}orch-server"
  server_startup_script = templatefile("${path.module}/../../../provider-gcp/nomad-cluster/scripts/start-server.sh", {
    NUM_SERVERS                  = var.server_cluster_size
    CLUSTER_TAG_NAME             = "orch"
    SCRIPTS_BUCKET               = var.cluster_setup_bucket_name
    NOMAD_TOKEN                  = var.nomad_acl_token_secret
    CONSUL_TOKEN                 = var.consul_acl_token_secret
    RUN_CONSUL_FILE_HASH         = "oci" # OCI uses cloud-init, hash not needed
    RUN_NOMAD_FILE_HASH          = "oci"
    CONSUL_GOSSIP_ENCRYPTION_KEY = random_id.consul_gossip_encryption_key.b64_std
  })
}

resource "oci_core_instance_configuration" "server" {
  compartment_id = var.oci_compartment_id
  display_name   = "${local.server_pool_name}-config"

  instance_details {
    instance_type = "compute"

    launch_details {
      compartment_id      = var.oci_compartment_id
      availability_domain = var.oci_availability_domain
      display_name        = local.server_pool_name
      shape               = var.server_machine_type

      shape_config {
        ocpus         = var.server_ocpus
        memory_in_gbs = var.server_memory_gb
      }

      source_details {
        source_type             = "image"
        image_id                = local.orch_image_id
        boot_volume_size_in_gbs = 50
      }

      create_vnic_details {
        subnet_id                 = module.network.public_subnet_id
        assign_public_ip          = true
        nsg_ids                   = [module.network.cluster_nsg_id]
        display_name              = "${local.server_pool_name}-vnic"
      }

      metadata = {
        ssh_authorized_keys = var.ssh_public_key
        user_data           = base64encode(local.server_startup_script)
      }

      freeform_tags = var.labels
    }
  }

  freeform_tags = var.labels
}

resource "oci_core_instance_pool" "server" {
  compartment_id            = var.oci_compartment_id
  instance_configuration_id = oci_core_instance_configuration.server.id
  display_name              = "${local.server_pool_name}-pool"
  size                      = var.server_cluster_size

  placement_configurations {
    availability_domain = var.oci_availability_domain
    primary_subnet_id   = module.network.public_subnet_id
  }

  freeform_tags = var.labels
}

# Register server instances with the Nomad LB backend set
resource "oci_load_balancer_backend" "server" {
  count            = var.server_cluster_size
  load_balancer_id = module.network.lb_id
  backendset_name  = module.network.nomad_backend_set_name
  ip_address       = oci_core_instance_pool.server.load_balancers[count.index].ip_address
  port             = var.nomad_port
}
