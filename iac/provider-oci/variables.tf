# OCI-specific variables (replace GCP equivalents)
variable "oci_compartment_id" {
  description = "The OCI compartment OCID to deploy resources in"
  type        = string
}

variable "oci_region" {
  description = "The OCI region to deploy resources in (e.g. ap-tokyo-1)"
  type        = string
}

variable "oci_availability_domain" {
  description = "The OCI availability domain (e.g. xxxx:AP-TOKYO-1-AD-1)"
  type        = string
}

variable "oci_tenancy_id" {
  description = "The OCI tenancy OCID"
  type        = string
}

# Cluster sizing — same interface as GCP
variable "server_cluster_size" {
  type = number
}

variable "server_machine_type" {
  description = "OCI shape for Nomad server nodes (e.g. VM.Standard.E4.Flex)"
  type        = string
}

variable "client_cluster_size" {
  type    = number
  default = 0
}

variable "client_cluster_size_max" {
  type    = number
  default = 0
}

variable "client_cluster_autoscaling_cpu_target" {
  description = "Target CPU utilization for client autoscaling (0.0-1.0)"
  type        = number
  default     = 0.6
}

variable "client_cluster_autoscaling_memory_target" {
  description = "Target memory utilization percentage for client autoscaling"
  type        = number
  default     = 85
}

variable "client_machine_type" {
  description = "OCI shape for client/orchestrator nodes — MUST be Intel (VM.Standard3.Flex) for nested KVM"
  type        = string
}

variable "api_cluster_size" {
  type = number
}

variable "api_machine_type" {
  description = "OCI shape for API nodes (e.g. VM.Standard.E4.Flex)"
  type        = string
}

variable "api_node_pool" {
  type    = string
  default = "api"
}

variable "api_use_nat" {
  type        = bool
  description = "Whether API nodes should use NAT with dedicated external IPs."
  default     = false
}

variable "api_nat_ips" {
  type        = list(string)
  description = "List of reserved public IP OCIDs to use for NAT."
  default     = []
}

variable "api_nat_min_ports_per_vm" {
  type    = number
  default = 170
}

variable "api_resources_cpu_count" {
  type    = number
  default = 2
}

variable "api_resources_memory_mb" {
  type    = number
  default = 2048
}

variable "build_cluster_size" {
  type = number
}

variable "build_machine_type" {
  description = "OCI shape for build nodes (e.g. VM.Standard.E4.Flex)"
  type        = string
}

variable "build_node_pool" {
  type    = string
  default = "build"
}

variable "build_cluster_root_disk_size_gb" {
  type        = number
  description = "The size of the root boot volume for the build machines in GB"
  default     = 200
}

variable "build_cluster_cache_disk_size_gb" {
  type        = number
  description = "The size of the cache block volume for the build machines in GB"
  default     = 200
}

variable "build_cluster_cache_disk_type" {
  description = "OCI block volume performance tier for cache (0=Lower Cost, 10=Balanced, 20=Higher Performance, 30=Ultra High Performance)"
  type        = number
  default     = 20
}

variable "clickhouse_cluster_size" {
  type = number
}

variable "clickhouse_machine_type" {
  type = string
}

variable "clickhouse_database_name" {
  description = "The name of the ClickHouse database to create."
  type        = string
  default     = "default"
}

variable "clickhouse_job_constraint_prefix" {
  description = "The prefix to use for the job constraint of the instance in the metadata."
  type        = string
  default     = "clickhouse"
}

variable "clickhouse_node_pool" {
  description = "The name of the Nomad pool."
  type        = string
  default     = "clickhouse"
}

variable "clickhouse_server_service_port" {
  type = object({
    name = string
    port = number
  })
  default = {
    name = "clickhouse"
    port = 9000
  }
}

variable "clickhouse_health_port" {
  type = object({
    name = string
    port = number
    path = string
  })
  default = {
    name = "clickhouse-health"
    port = 8123
    path = "/health"
  }
}

variable "client_proxy_count" {
  type    = number
  default = 1
}

variable "ingress_count" {
  type    = number
  default = 1
}

variable "client_proxy_resources_memory_mb" {
  type    = number
  default = 1024
}

variable "client_proxy_resources_cpu_count" {
  type    = number
  default = 1
}

variable "client_proxy_update_max_parallel" {
  type        = number
  description = "The number of client proxies to update in parallel during a rolling update."
  default     = 1
}

variable "edge_api_port" {
  type = object({
    name = string
    port = number
    path = string
  })
  default = {
    name = "edge-api"
    port = 3001
    path = "/health/traffic"
  }
}

variable "edge_proxy_port" {
  type = object({
    name = string
    port = number
  })
  default = {
    name = "session"
    port = 3002
  }
}

variable "loki_cluster_size" {
  type    = number
  default = 0
}

variable "loki_machine_type" {
  type    = string
  default = "VM.Standard.E4.Flex"
}

variable "loki_node_pool" {
  type    = string
  default = "loki"
}

variable "api_port" {
  type = object({
    name        = string
    port        = number
    health_path = string
  })
  default = {
    name        = "api"
    port        = 50001
    health_path = "/health"
  }
}

variable "ingress_port" {
  type = object({
    name        = string
    port        = number
    health_path = string
  })
  default = {
    name        = "ingress"
    port        = 8800
    health_path = "/ping"
  }
}

variable "docker_reverse_proxy_port" {
  type = object({
    name        = string
    port        = number
    health_path = string
  })
  default = {
    name        = "docker-reverse-proxy"
    port        = 5000
    health_path = "/health"
  }
}

variable "redis_port" {
  type = object({
    name = string
    port = number
  })
  default = {
    name = "redis"
    port = 6379
  }
}

variable "nomad_port" {
  type    = number
  default = 4646
}

variable "allow_sandbox_internet" {
  type    = bool
  default = true
}

variable "client_cluster_cache_disk_size_gb" {
  type        = number
  description = "The size of the cache block volume for the orchestrator machines in GB"
  default     = 500
}

variable "client_cluster_cache_disk_type" {
  description = "OCI block volume performance tier for client cache"
  type        = number
  default     = 20
}

variable "orchestrator_node_pool" {
  type    = string
  default = "default"
}

variable "orchestrator_port" {
  type    = number
  default = 5008
}

variable "orchestrator_proxy_port" {
  type    = number
  default = 5007
}

variable "template_manager_port" {
  type    = number
  default = 5008
}

variable "envd_timeout" {
  type    = string
  default = "40s"
}

variable "environment" {
  type    = string
  default = "prod"
}

variable "otel_collector_resources_memory_mb" {
  type    = number
  default = 1024
}

variable "otel_collector_resources_cpu_count" {
  type    = number
  default = 0.5
}

variable "clickhouse_resources_memory_mb" {
  type    = number
  default = 8192
}

variable "clickhouse_resources_cpu_count" {
  type    = number
  default = 4
}

variable "otel_tracing_print" {
  description = "Whether to print OTEL traces to stdout"
  type        = bool
  default     = false
}

variable "domain_name" {
  type        = string
  description = "The domain name where e2b will run"
}

variable "additional_api_services_json" {
  type        = string
  description = "Additional path rules for LB routing (JSON string)"
  default     = ""
}

variable "prefix" {
  type        = string
  description = "The prefix to use for all resources in this module"
  default     = "e2b-"
}

variable "labels" {
  description = "Freeform tags to attach to resources"
  type        = map(string)
  default = {
    "app"       = "e2b"
    "terraform" = "true"
  }
}

variable "loki_resources_memory_mb" {
  type    = number
  default = 2048
}

variable "loki_resources_cpu_count" {
  type    = number
  default = 1
}

variable "loki_service_port" {
  type = object({
    name = string
    port = number
  })
  default = {
    name = "loki"
    port = 3100
  }
}

variable "template_bucket_name" {
  type        = string
  description = "The name of the FC template bucket"
  default     = ""
}

variable "redis_managed" {
  default = false
  type    = bool
}

variable "filestore_cache_enabled" {
  type        = bool
  description = "Set to true to enable OCI File Storage (NFS) cache."
  default     = false
}

variable "filestore_cache_capacity_gb" {
  type        = number
  description = "The capacity of the OCI File Storage in GB"
  default     = 0
}

variable "filestore_cache_cleanup_disk_usage_target" {
  type    = number
  default = 90
}

variable "filestore_cache_cleanup_dry_run" {
  type    = bool
  default = false
}

variable "filestore_cache_cleanup_files_per_loop" {
  type    = number
  default = 10000
}

variable "filestore_cache_cleanup_deletions_per_loop" {
  type    = number
  default = 900
}

variable "build_base_hugepages_percentage" {
  description = "The percentage of memory to use for preallocated hugepages."
  type        = number
  default     = 60
}

variable "orchestrator_base_hugepages_percentage" {
  description = "The percentage of memory to use for preallocated hugepages."
  type        = number
  default     = 80
}

variable "remote_repository_enabled" {
  type        = bool
  description = "Set to true to enable remote repository cache."
  default     = false
}

variable "build_cluster_cache_disk_count" {
  type        = number
  description = "The number of block volumes for build cache."
  default     = 1
}

variable "client_cluster_cache_disk_count" {
  type        = number
  description = "The number of block volumes for client/sandbox cache."
  default     = 1
}

# OCI-specific OCPU/memory for flex shapes
variable "server_ocpus" {
  description = "Number of OCPUs for server (control) nodes"
  type        = number
  default     = 1
}

variable "server_memory_gb" {
  description = "Memory in GB for server (control) nodes"
  type        = number
  default     = 8
}

variable "api_ocpus" {
  description = "Number of OCPUs for API nodes"
  type        = number
  default     = 2
}

variable "api_memory_gb" {
  description = "Memory in GB for API nodes"
  type        = number
  default     = 16
}

variable "client_ocpus" {
  description = "Number of OCPUs for client/orchestrator nodes"
  type        = number
  default     = 2
}

variable "client_memory_gb" {
  description = "Memory in GB for client/orchestrator nodes"
  type        = number
  default     = 16
}

variable "build_ocpus" {
  description = "Number of OCPUs for build nodes"
  type        = number
  default     = 2
}

variable "build_memory_gb" {
  description = "Memory in GB for build nodes"
  type        = number
  default     = 16
}

# SSH key for OCI instances
variable "ssh_public_key" {
  description = "SSH public key for instance access"
  type        = string
  default     = ""
}
