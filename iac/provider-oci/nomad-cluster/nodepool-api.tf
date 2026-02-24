# ============================================================
# API Node Pool — OCI Instance Pool
# Replaces GCP google_compute_instance_group_manager for API
# ============================================================

locals {
  api_pool_name = "${var.prefix}orch-api"
  api_startup_script = templatefile("${path.module}/../../../provider-gcp/nomad-cluster/scripts/start-api.sh", {
    CLUSTER_TAG_NAME             = "orch"
    SCRIPTS_BUCKET               = var.cluster_setup_bucket_name
    FC_KERNELS_BUCKET_NAME       = var.fc_kernels_bucket_name
    FC_VERSIONS_BUCKET_NAME      = var.fc_versions_bucket_name
    FC_ENV_PIPELINE_BUCKET_NAME  = var.fc_env_pipeline_bucket_name
    DOCKER_CONTEXTS_BUCKET_NAME  = var.docker_contexts_bucket_name
    GCP_REGION                   = var.oci_region
    GOOGLE_SERVICE_ACCOUNT_KEY   = "" # OCI uses instance principal
    NOMAD_TOKEN                  = var.nomad_acl_token_secret
    CONSUL_TOKEN                 = var.consul_acl_token_secret
    RUN_CONSUL_FILE_HASH         = "oci"
    RUN_NOMAD_FILE_HASH          = "oci"
    CONSUL_GOSSIP_ENCRYPTION_KEY = random_id.consul_gossip_encryption_key.b64_std
    CONSUL_DNS_REQUEST_TOKEN     = random_uuid.consul_dns_request_token.result
    NODE_POOL                    = var.api_node_pool
  })
}

resource "oci_core_instance_configuration" "api" {
  compartment_id = var.oci_compartment_id
  display_name   = "${local.api_pool_name}-config"

  instance_details {
    instance_type = "compute"

    launch_details {
      compartment_id      = var.oci_compartment_id
      availability_domain = var.oci_availability_domain
      display_name        = local.api_pool_name
      shape               = var.api_machine_type

      shape_config {
        ocpus         = var.api_ocpus
        memory_in_gbs = var.api_memory_gb
      }

      source_details {
        source_type             = "image"
        image_id                = local.orch_image_id
        boot_volume_size_in_gbs = 200
      }

      create_vnic_details {
        subnet_id                 = module.network.public_subnet_id
        assign_public_ip          = true
        nsg_ids                   = [module.network.cluster_nsg_id]
        display_name              = "${local.api_pool_name}-vnic"
      }

      metadata = {
        ssh_authorized_keys = var.ssh_public_key
        user_data           = base64encode(local.api_startup_script)
      }

      freeform_tags = var.labels
    }
  }

  freeform_tags = var.labels
}

resource "oci_core_instance_pool" "api" {
  compartment_id            = var.oci_compartment_id
  instance_configuration_id = oci_core_instance_configuration.api.id
  display_name              = "${local.api_pool_name}-pool"
  size                      = var.api_cluster_size

  placement_configurations {
    availability_domain = var.oci_availability_domain
    primary_subnet_id   = module.network.public_subnet_id
  }

  load_balancers {
    backend_set_name = module.network.api_backend_set_name
    load_balancer_id = module.network.lb_id
    port             = var.api_port.port
    vnic_selection   = "PrimaryVnic"
  }

  lifecycle {
    ignore_changes = [load_balancers]
  }

  freeform_tags = var.labels
}
