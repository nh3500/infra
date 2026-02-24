# ============================================================
# Build Node Pool — OCI Instance Pool
# Replaces GCP google_compute_instance_group_manager for build
# Build nodes do NOT need nested virt — can use AMD shapes
# ============================================================

locals {
  build_pool_name = "${var.prefix}orch-build"
  build_startup_script = templatefile("${path.module}/../../../provider-gcp/nomad-cluster/scripts/start-client.sh", {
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
    NFS_IP_ADDRESS               = var.filestore_cache_enabled ? module.filestore[0].nfs_ip_address : ""
    NFS_MOUNT_PATH               = local.nfs_mount_path
    NFS_MOUNT_SUBDIR             = local.nfs_mount_subdir
    NFS_MOUNT_OPTS               = local.nfs_mount_opts
    USE_FILESTORE_CACHE          = var.filestore_cache_enabled
    NODE_POOL                    = var.build_node_pool
    BASE_HUGEPAGES_PERCENTAGE    = var.build_base_hugepages_percentage
    LOCAL_CACHE_DISK_COUNT       = var.build_cluster_cache_disk_count
  })
}

resource "oci_core_instance_configuration" "build" {
  compartment_id = var.oci_compartment_id
  display_name   = "${local.build_pool_name}-config"

  instance_details {
    instance_type = "compute"

    launch_details {
      compartment_id      = var.oci_compartment_id
      availability_domain = var.oci_availability_domain
      display_name        = local.build_pool_name
      shape               = var.build_machine_type

      shape_config {
        ocpus         = var.build_ocpus
        memory_in_gbs = var.build_memory_gb
      }

      source_details {
        source_type             = "image"
        image_id                = local.orch_image_id
        boot_volume_size_in_gbs = var.build_cluster_root_disk_size_gb
      }

      create_vnic_details {
        subnet_id                 = module.network.public_subnet_id
        assign_public_ip          = true
        nsg_ids                   = [module.network.cluster_nsg_id]
        display_name              = "${local.build_pool_name}-vnic"
      }

      metadata = {
        ssh_authorized_keys = var.ssh_public_key
        user_data           = base64encode(local.build_startup_script)
      }

      freeform_tags = var.labels
    }

    # Cache block volumes — created per instance, deleted with instance
    dynamic "block_volumes" {
      for_each = range(var.build_cluster_cache_disk_count)
      content {
        create_details {
          compartment_id = var.oci_compartment_id
          display_name   = "${local.build_pool_name}-cache-${block_volumes.value}"
          size_in_gbs    = var.build_cluster_cache_disk_size_gb
          vpus_per_gb    = var.build_cluster_cache_disk_type # default 20 (Higher Performance)
        }
        attach_details {
          type         = "paravirtualized"
          display_name = "${local.build_pool_name}-cache-${block_volumes.value}"
          is_read_only = false
          is_shareable = false
        }
      }
    }
  }

  freeform_tags = var.labels
}

resource "oci_core_instance_pool" "build" {
  compartment_id            = var.oci_compartment_id
  instance_configuration_id = oci_core_instance_configuration.build.id
  display_name              = "${local.build_pool_name}-pool"
  size                      = var.build_cluster_size

  placement_configurations {
    availability_domain = var.oci_availability_domain
    primary_subnet_id   = module.network.public_subnet_id
  }

  freeform_tags = var.labels
}
