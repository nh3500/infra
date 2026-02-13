terraform {
  required_version = ">= 1.5.0, < 1.6.0"

  # OCI Object Storage has S3-compatible API — use S3 backend
  backend "s3" {
    # Configured via -backend-config in Makefile:
    #   bucket, key, region, endpoint, skip_region_validation, etc.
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

    cloudflare = {
      source  = "cloudflare/cloudflare"
      version = "4.19.0"
    }

    nomad = {
      source  = "hashicorp/nomad"
      version = "2.1.0"
    }

    random = {
      source  = "hashicorp/random"
      version = "3.5.1"
    }
  }
}

provider "oci" {
  region = var.oci_region
}

# Fetch routing domains from OCI Vault
data "oci_vault_secret" "routing_domains" {
  secret_id = module.init.routing_domains_secret_id
}

data "oci_secrets_secretbundle" "routing_domains" {
  secret_id = data.oci_vault_secret.routing_domains.id
}

locals {
  additional_domains = jsondecode(base64decode(data.oci_secrets_secretbundle.routing_domains.secret_bundle_content[0].content))
}

module "init" {
  source = "./init"

  labels = var.labels
  prefix = var.prefix

  oci_compartment_id = var.oci_compartment_id
  oci_region         = var.oci_region
  oci_tenancy_id     = var.oci_tenancy_id

  template_bucket_name = var.template_bucket_name
}

module "cluster" {
  source = "./nomad-cluster"

  environment = var.environment

  oci_compartment_id      = var.oci_compartment_id
  oci_region              = var.oci_region
  oci_availability_domain = var.oci_availability_domain
  oci_tenancy_id          = var.oci_tenancy_id

  cloudflare_api_token = module.init.cloudflare_api_token

  client_cluster_size_max                  = var.client_cluster_size_max
  client_cluster_autoscaling_cpu_target    = var.client_cluster_autoscaling_cpu_target
  client_cluster_autoscaling_memory_target = var.client_cluster_autoscaling_memory_target
  build_cluster_root_disk_size_gb          = var.build_cluster_root_disk_size_gb

  api_cluster_size        = var.api_cluster_size
  build_cluster_size      = var.build_cluster_size
  clickhouse_cluster_size = var.clickhouse_cluster_size
  client_cluster_size     = var.client_cluster_size
  server_cluster_size     = var.server_cluster_size
  loki_cluster_size       = var.loki_cluster_size

  build_cluster_cache_disk_count  = var.build_cluster_cache_disk_count
  client_cluster_cache_disk_count = var.client_cluster_cache_disk_count

  server_machine_type     = var.server_machine_type
  client_machine_type     = var.client_machine_type
  api_machine_type        = var.api_machine_type
  build_machine_type      = var.build_machine_type
  clickhouse_machine_type = var.clickhouse_machine_type
  loki_machine_type       = var.loki_machine_type

  server_ocpus   = var.server_ocpus
  server_memory_gb = var.server_memory_gb
  api_ocpus      = var.api_ocpus
  api_memory_gb  = var.api_memory_gb
  client_ocpus   = var.client_ocpus
  client_memory_gb = var.client_memory_gb
  build_ocpus    = var.build_ocpus
  build_memory_gb = var.build_memory_gb

  api_node_pool          = var.api_node_pool
  build_node_pool        = var.build_node_pool
  clickhouse_node_pool   = var.clickhouse_node_pool
  loki_node_pool         = var.loki_node_pool
  orchestrator_node_pool = var.orchestrator_node_pool

  ingress_port              = var.ingress_port
  edge_api_port             = var.edge_api_port
  edge_proxy_port           = var.edge_proxy_port
  api_port                  = var.api_port
  docker_reverse_proxy_port = var.docker_reverse_proxy_port
  nomad_port                = var.nomad_port
  domain_name               = var.domain_name

  additional_domains = local.additional_domains

  docker_contexts_bucket_name = module.init.envs_docker_context_bucket_name
  cluster_setup_bucket_name   = module.init.cluster_setup_bucket_name
  fc_env_pipeline_bucket_name = module.init.fc_env_pipeline_bucket_name
  fc_kernels_bucket_name      = module.init.fc_kernels_bucket_name
  fc_versions_bucket_name     = module.init.fc_versions_bucket_name

  consul_acl_token_secret = module.init.consul_acl_token_secret
  nomad_acl_token_secret  = module.init.nomad_acl_token_secret

  filestore_cache_enabled     = var.filestore_cache_enabled
  filestore_cache_capacity_gb = var.filestore_cache_capacity_gb

  build_base_hugepages_percentage        = var.build_base_hugepages_percentage
  orchestrator_base_hugepages_percentage = var.orchestrator_base_hugepages_percentage

  labels = var.labels
  prefix = var.prefix

  ssh_public_key = var.ssh_public_key

  dynamic_group_id = module.init.dynamic_group_id
}

# OCI Vault secrets for API (created at top level like GCP)
resource "oci_vault_secret" "postgres_connection_string" {
  compartment_id = var.oci_compartment_id
  vault_id       = module.init.vault_id
  key_id         = module.init.vault_key_id
  secret_name    = "${var.prefix}postgres-connection-string"

  secret_content {
    content_type = "BASE64"
    content      = base64encode(" ")
  }

  lifecycle {
    ignore_changes = [secret_content]
  }
}

resource "oci_vault_secret" "supabase_jwt_secrets" {
  compartment_id = var.oci_compartment_id
  vault_id       = module.init.vault_id
  key_id         = module.init.vault_key_id
  secret_name    = "${var.prefix}supabase-jwt-secrets"

  secret_content {
    content_type = "BASE64"
    content      = base64encode(" ")
  }

  lifecycle {
    ignore_changes = [secret_content]
  }
}

resource "oci_vault_secret" "redis_cluster_url" {
  compartment_id = var.oci_compartment_id
  vault_id       = module.init.vault_id
  key_id         = module.init.vault_key_id
  secret_name    = "${var.prefix}redis-cluster-url"

  secret_content {
    content_type = "BASE64"
    content      = base64encode(" ")
  }

  lifecycle {
    ignore_changes = [secret_content]
  }
}

resource "oci_vault_secret" "posthog_api_key" {
  compartment_id = var.oci_compartment_id
  vault_id       = module.init.vault_id
  key_id         = module.init.vault_key_id
  secret_name    = "${var.prefix}posthog-api-key"

  secret_content {
    content_type = "BASE64"
    content      = base64encode(" ")
  }

  lifecycle {
    ignore_changes = [secret_content]
  }
}

resource "random_password" "api_secret" {
  length  = 32
  special = false
}

resource "oci_vault_secret" "api_secret" {
  compartment_id = var.oci_compartment_id
  vault_id       = module.init.vault_id
  key_id         = module.init.vault_key_id
  secret_name    = "${var.prefix}api-secret"

  secret_content {
    content_type = "BASE64"
    content      = base64encode(random_password.api_secret.result)
  }
}

resource "random_password" "api_admin_secret" {
  length  = 32
  special = true
}

resource "oci_vault_secret" "api_admin_token" {
  compartment_id = var.oci_compartment_id
  vault_id       = module.init.vault_id
  key_id         = module.init.vault_key_id
  secret_name    = "${var.prefix}api-admin-token"

  secret_content {
    content_type = "BASE64"
    content      = base64encode(random_password.api_admin_secret.result)
  }
}

resource "random_password" "sandbox_access_token_hash_seed" {
  length  = 32
  special = false
}

resource "random_password" "edge_api_secret" {
  length  = 32
  special = false
}

# Nomad module — uses symlinked provider-gcp/nomad/ (cloud-agnostic jobs)
module "nomad" {
  source = "./nomad"

  prefix              = var.prefix
  gcp_project_id      = var.oci_compartment_id # Nomad module uses this for naming; pass compartment ID
  gcp_region          = var.oci_region
  gcp_zone            = var.oci_availability_domain
  client_machine_type = var.client_machine_type

  consul_acl_token_secret       = module.init.consul_acl_token_secret
  nomad_acl_token_secret        = module.init.nomad_acl_token_secret
  nomad_port                    = var.nomad_port
  otel_tracing_print            = var.otel_tracing_print
  orchestration_repository_name = module.init.orchestration_repository_name

  # Clickhouse
  clickhouse_resources_cpu_count   = var.clickhouse_resources_cpu_count
  clickhouse_resources_memory_mb   = var.clickhouse_resources_memory_mb
  clickhouse_database              = var.clickhouse_database_name
  clickhouse_backups_bucket_name   = module.init.clickhouse_backups_bucket_name
  clickhouse_server_count          = var.clickhouse_cluster_size
  clickhouse_server_port           = var.clickhouse_server_service_port
  clickhouse_job_constraint_prefix = var.clickhouse_job_constraint_prefix
  clickhouse_node_pool             = var.clickhouse_node_pool

  # Ingress
  ingress_port  = var.ingress_port
  ingress_count = var.ingress_count

  # API
  api_resources_cpu_count                   = var.api_resources_cpu_count
  api_resources_memory_mb                   = var.api_resources_memory_mb
  api_machine_count                         = var.api_cluster_size
  api_node_pool                             = var.api_node_pool
  api_port                                  = var.api_port
  environment                               = var.environment
  google_service_account_key                = "" # OCI uses instance principal instead
  api_secret                                = random_password.api_secret.result
  custom_envs_repository_name               = module.init.custom_envs_repository_name
  postgres_connection_string_secret_name    = oci_vault_secret.postgres_connection_string.name
  supabase_jwt_secrets_secret_name          = oci_vault_secret.supabase_jwt_secrets.name
  posthog_api_key_secret_name               = oci_vault_secret.posthog_api_key.name
  analytics_collector_host_secret_name      = module.init.analytics_collector_host_secret_name
  analytics_collector_api_token_secret_name = module.init.analytics_collector_api_token_secret_name
  api_admin_token                           = random_password.api_admin_secret.result
  redis_cluster_url_secret_version          = oci_vault_secret.redis_cluster_url
  redis_tls_ca_base64_secret_version        = module.init.redis_tls_ca_base64_secret
  sandbox_access_token_hash_seed            = random_password.sandbox_access_token_hash_seed.result

  # Client Proxy
  client_proxy_count               = var.client_proxy_count
  client_proxy_resources_cpu_count = var.client_proxy_resources_cpu_count
  client_proxy_resources_memory_mb = var.client_proxy_resources_memory_mb
  client_proxy_update_max_parallel = var.client_proxy_update_max_parallel

  edge_proxy_port = var.edge_proxy_port
  edge_api_port   = var.edge_api_port
  edge_api_secret = random_password.edge_api_secret.result

  domain_name = var.domain_name

  # Logs
  loki_node_pool           = var.loki_node_pool
  loki_machine_count       = var.loki_cluster_size
  loki_resources_memory_mb = var.loki_resources_memory_mb
  loki_resources_cpu_count = var.loki_resources_cpu_count

  loki_bucket_name  = module.init.loki_bucket_name
  loki_service_port = var.loki_service_port

  # Otel Collector
  otel_collector_resources_memory_mb = var.otel_collector_resources_memory_mb
  otel_collector_resources_cpu_count = var.otel_collector_resources_cpu_count

  # Docker reverse proxy
  docker_reverse_proxy_port                = var.docker_reverse_proxy_port
  docker_reverse_proxy_service_account_key = "" # OCI uses instance principal

  # Orchestrator
  orchestrator_node_pool      = var.orchestrator_node_pool
  allow_sandbox_internet      = var.allow_sandbox_internet
  orchestrator_port           = var.orchestrator_port
  orchestrator_proxy_port     = var.orchestrator_proxy_port
  fc_env_pipeline_bucket_name = module.init.fc_env_pipeline_bucket_name
  envd_timeout                = var.envd_timeout

  # Template manager
  builder_node_pool               = var.build_node_pool
  template_manager_port           = var.template_manager_port
  template_bucket_name            = module.init.fc_template_bucket_name
  build_cache_bucket_name         = module.init.fc_build_cache_bucket_name
  template_manager_machine_count  = var.build_cluster_size
  dockerhub_remote_repository_url = var.remote_repository_enabled ? module.remote_repository[0].dockerhub_remote_repository_url : ""

  # Redis
  redis_managed = var.redis_managed
  redis_port    = var.redis_port

  launch_darkly_api_key_secret_name = module.init.launch_darkly_api_key_secret_name

  # Filestore
  shared_chunk_cache_path                    = module.cluster.shared_chunk_cache_path
  filestore_cache_cleanup_disk_usage_target  = var.filestore_cache_cleanup_disk_usage_target
  filestore_cache_cleanup_dry_run            = var.filestore_cache_cleanup_dry_run
  filestore_cache_cleanup_deletions_per_loop = var.filestore_cache_cleanup_deletions_per_loop
  filestore_cache_cleanup_files_per_loop     = var.filestore_cache_cleanup_files_per_loop
}

module "redis" {
  source = "./redis"
  count  = var.redis_managed ? 1 : 0

  oci_compartment_id = var.oci_compartment_id
  oci_region         = var.oci_region
  prefix             = var.prefix
  subnet_id          = module.cluster.private_subnet_id
}

module "remote_repository" {
  source = "./remote-repository"

  count = var.remote_repository_enabled ? 1 : 0

  prefix             = var.prefix
  oci_compartment_id = var.oci_compartment_id
}
