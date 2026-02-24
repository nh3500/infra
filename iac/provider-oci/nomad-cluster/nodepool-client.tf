# ============================================================
# Client/Orchestrator Node Pool — OCI Instance Pool
# CRITICAL: Must use Intel shape (VM.Standard3.Flex) for nested KVM/Firecracker
# Replaces GCP google_compute_region_instance_group_manager for clients
# ============================================================

locals {
  client_pool_name = "${var.prefix}orch-client"
  client_startup_script = templatefile("${path.module}/../../../provider-gcp/nomad-cluster/scripts/start-client.sh", {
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
    NODE_POOL                    = var.orchestrator_node_pool
    BASE_HUGEPAGES_PERCENTAGE    = var.orchestrator_base_hugepages_percentage
    LOCAL_CACHE_DISK_COUNT       = var.client_cluster_cache_disk_count
  })
}

resource "oci_core_instance_configuration" "client" {
  compartment_id = var.oci_compartment_id
  display_name   = "${local.client_pool_name}-config"

  instance_details {
    instance_type = "compute"

    launch_details {
      compartment_id      = var.oci_compartment_id
      availability_domain = var.oci_availability_domain
      display_name        = local.client_pool_name

      # MUST be Intel shape for nested virtualization (Firecracker/KVM)
      shape = var.client_machine_type

      shape_config {
        ocpus         = var.client_ocpus
        memory_in_gbs = var.client_memory_gb
      }

      # Intel shapes support nested virtualization natively on OCI
      # No additional license needed (unlike GCP's enable-vmx image license)
      platform_config {
        type                               = "INTEL_VM"
        are_virtual_instructions_enabled   = true  # Enable nested virt (VT-x passthrough)
        is_symmetric_multi_threading_enabled = true
      }

      source_details {
        source_type             = "image"
        image_id                = local.orch_image_id
        boot_volume_size_in_gbs = 300
      }

      create_vnic_details {
        subnet_id                 = module.network.public_subnet_id
        assign_public_ip          = true
        nsg_ids                   = [module.network.cluster_nsg_id]
        display_name              = "${local.client_pool_name}-vnic"
      }

      metadata = {
        ssh_authorized_keys = var.ssh_public_key
        user_data           = base64encode(local.client_startup_script)
      }

      freeform_tags = var.labels
    }

    # Cache block volumes — created per instance, deleted with instance
    dynamic "block_volumes" {
      for_each = range(var.client_cluster_cache_disk_count)
      content {
        create_details {
          compartment_id = var.oci_compartment_id
          display_name   = "${local.client_pool_name}-cache-${block_volumes.value}"
          size_in_gbs    = var.client_cluster_cache_disk_size_gb
          vpus_per_gb    = var.client_cluster_cache_disk_type # default 20 (Higher Performance)
        }
        attach_details {
          type         = "paravirtualized"
          display_name = "${local.client_pool_name}-cache-${block_volumes.value}"
          is_read_only = false
          is_shareable = false
        }
      }
    }
  }

  freeform_tags = var.labels
}

resource "oci_core_instance_pool" "client" {
  compartment_id            = var.oci_compartment_id
  instance_configuration_id = oci_core_instance_configuration.client.id
  display_name              = "${local.client_pool_name}-pool"
  size                      = var.client_cluster_size

  placement_configurations {
    availability_domain = var.oci_availability_domain
    primary_subnet_id   = module.network.public_subnet_id
  }

  # docker.<domain> → docker-reverse-proxy
  load_balancers {
    backend_set_name = module.network.docker_reverse_proxy_backend_set_name
    load_balancer_id = module.network.lb_id
    port             = var.docker_reverse_proxy_port.port
    vnic_selection   = "PrimaryVnic"
  }

  # *.<domain> → session/client-proxy
  load_balancers {
    backend_set_name = module.network.session_backend_set_name
    load_balancer_id = module.network.lb_id
    port             = var.edge_proxy_port.port
    vnic_selection   = "PrimaryVnic"
  }

  lifecycle {
    ignore_changes = [load_balancers]
  }

  freeform_tags = var.labels
}

# Autoscaling for client pool
resource "oci_autoscaling_auto_scaling_configuration" "client" {
  count = var.client_cluster_size < var.client_cluster_size_max ? 1 : 0

  compartment_id       = var.oci_compartment_id
  display_name         = "${local.client_pool_name}-autoscaler"
  cool_down_in_seconds = 240

  auto_scaling_resources {
    id   = oci_core_instance_pool.client.id
    type = "instancePool"
  }

  policies {
    display_name = "cpu-autoscale"
    policy_type  = "threshold"
    capacity {
      initial = var.client_cluster_size
      max     = var.client_cluster_size_max
      min     = var.client_cluster_size
    }

    rules {
      display_name = "scale-out"
      action {
        type  = "CHANGE_COUNT_BY"
        value = 1
      }
      metric {
        metric_type = "CPU_UTILIZATION"
        threshold {
          operator = "GT"
          value    = var.client_cluster_autoscaling_cpu_target * 100
        }
      }
    }

    rules {
      display_name = "scale-in"
      action {
        type  = "CHANGE_COUNT_BY"
        value = -1
      }
      metric {
        metric_type = "CPU_UTILIZATION"
        threshold {
          operator = "LT"
          value    = (var.client_cluster_autoscaling_cpu_target * 100) - 20
        }
      }
    }
  }

  is_enabled = true
}
