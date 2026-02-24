variable "prefix" {
  type = string
}

variable "environment" {
  type = string
}

variable "oci_compartment_id" {
  type = string
}

variable "oci_region" {
  type = string
}

variable "oci_availability_domain" {
  type = string
}

variable "oci_tenancy_id" {
  type = string
}

variable "cloudflare_api_token" {
  type = string
}

variable "server_cluster_size" {
  type = number
}

variable "server_machine_type" {
  type = string
}

variable "server_ocpus" {
  type = number
}

variable "server_memory_gb" {
  type = number
}

variable "api_cluster_size" {
  type = number
}

variable "api_machine_type" {
  type = string
}

variable "api_ocpus" {
  type = number
}

variable "api_memory_gb" {
  type = number
}

variable "client_cluster_size" {
  type = number
}

variable "client_cluster_size_max" {
  type = number
}

variable "client_cluster_autoscaling_cpu_target" {
  type = number
}

variable "client_cluster_autoscaling_memory_target" {
  type = number
}

variable "client_machine_type" {
  type = string
}

variable "client_ocpus" {
  type = number
}

variable "client_memory_gb" {
  type = number
}

variable "build_cluster_size" {
  type = number
}

variable "build_machine_type" {
  type = string
}

variable "build_ocpus" {
  type = number
}

variable "build_memory_gb" {
  type = number
}

variable "build_cluster_root_disk_size_gb" {
  type = number
}

variable "clickhouse_cluster_size" {
  type = number
}

variable "clickhouse_machine_type" {
  type = string
}

variable "loki_cluster_size" {
  type = number
}

variable "loki_machine_type" {
  type = string
}

variable "api_node_pool" {
  type = string
}

variable "build_node_pool" {
  type = string
}

variable "clickhouse_node_pool" {
  type = string
}

variable "loki_node_pool" {
  type = string
}

variable "orchestrator_node_pool" {
  type = string
}

variable "edge_api_port" {
  type = object({
    name = string
    port = number
    path = string
  })
}

variable "edge_proxy_port" {
  type = object({
    name = string
    port = number
  })
}

variable "api_port" {
  type = object({
    name        = string
    port        = number
    health_path = string
  })
}

variable "ingress_port" {
  type = object({
    name        = string
    port        = number
    health_path = string
  })
}

variable "docker_reverse_proxy_port" {
  type = object({
    name        = string
    port        = number
    health_path = string
  })
}

variable "nomad_port" {
  type = number
}

variable "domain_name" {
  type = string
}

variable "additional_domains" {
  type = list(string)
}

variable "docker_contexts_bucket_name" {
  type = string
}

variable "cluster_setup_bucket_name" {
  type = string
}

variable "fc_env_pipeline_bucket_name" {
  type = string
}

variable "fc_kernels_bucket_name" {
  type = string
}

variable "fc_versions_bucket_name" {
  type = string
}

variable "consul_acl_token_secret" {
  type = string
}

variable "nomad_acl_token_secret" {
  type = string
}

variable "labels" {
  type = map(string)
}

variable "filestore_cache_enabled" {
  type    = bool
  default = false
}

variable "filestore_cache_capacity_gb" {
  type    = number
  default = 0
}

variable "build_base_hugepages_percentage" {
  type = number
}

variable "orchestrator_base_hugepages_percentage" {
  type = number
}

variable "build_cluster_cache_disk_count" {
  type = number
}

variable "build_cluster_cache_disk_size_gb" {
  description = "Size of each cache block volume for build nodes in GB"
  type        = number
  default     = 200
}

variable "build_cluster_cache_disk_type" {
  description = "OCI VPU per GB: 0=Lower Cost, 10=Balanced, 20=Higher Performance"
  type        = number
  default     = 20
}

variable "client_cluster_cache_disk_count" {
  type = number
}

variable "client_cluster_cache_disk_size_gb" {
  description = "Size of each cache block volume for client/orchestrator nodes in GB"
  type        = number
  default     = 375
}

variable "client_cluster_cache_disk_type" {
  description = "OCI VPU per GB: 0=Lower Cost, 10=Balanced, 20=Higher Performance"
  type        = number
  default     = 20
}

variable "ssh_public_key" {
  type    = string
  default = ""
}

variable "dynamic_group_id" {
  type = string
}
