output "vault_id" {
  value = oci_kms_vault.main.id
}

output "vault_key_id" {
  value = oci_kms_key.main.id
}

output "dynamic_group_id" {
  value = oci_identity_dynamic_group.infra_instances.id
}

output "consul_acl_token_secret" {
  value = random_uuid.consul_acl_token.result
}

output "nomad_acl_token_secret" {
  value = random_uuid.nomad_acl_token.result
}

output "cloudflare_api_token" {
  value = oci_vault_secret.cloudflare_api_token.id
}

output "routing_domains_secret_id" {
  value = oci_vault_secret.routing_domains.id
}

output "orchestration_repository_name" {
  value = oci_artifacts_container_repository.orchestration.display_name
}

output "custom_envs_repository_name" {
  value = oci_artifacts_container_repository.custom_environments.display_name
}

output "grafana_api_key_secret_name" {
  value = oci_vault_secret.grafana_api_key.name
}

output "launch_darkly_api_key_secret_name" {
  value = oci_vault_secret.launch_darkly_api_key.name
}

output "analytics_collector_host_secret_name" {
  value = oci_vault_secret.analytics_collector_host.name
}

output "analytics_collector_api_token_secret_name" {
  value = oci_vault_secret.analytics_collector_api_token.name
}

output "redis_tls_ca_base64_secret" {
  value = oci_vault_secret.redis_tls_ca_base64
}

output "loki_bucket_name" {
  value = oci_objectstorage_bucket.loki_storage.name
}

output "envs_docker_context_bucket_name" {
  value = oci_objectstorage_bucket.envs_docker_context.name
}

output "cluster_setup_bucket_name" {
  value = oci_objectstorage_bucket.setup_bucket.name
}

output "fc_env_pipeline_bucket_name" {
  value = oci_objectstorage_bucket.fc_env_pipeline.name
}

output "fc_kernels_bucket_name" {
  value = oci_objectstorage_bucket.fc_kernels.name
}

output "fc_versions_bucket_name" {
  value = oci_objectstorage_bucket.fc_versions.name
}

output "fc_template_bucket_name" {
  value = oci_objectstorage_bucket.fc_templates.name
}

output "fc_build_cache_bucket_name" {
  value = oci_objectstorage_bucket.fc_build_cache.name
}

output "clickhouse_backups_bucket_name" {
  value = oci_objectstorage_bucket.clickhouse_backups.name
}

output "bucket_namespace" {
  value = local.bucket_namespace
}
