# ============================================================
# OCI Init Module — Foundation resources
# Equivalent to provider-gcp/init/
# ============================================================

# --- OCI Vault for secrets management ---
resource "oci_kms_vault" "main" {
  compartment_id = var.oci_compartment_id
  display_name   = "${var.prefix}vault"
  vault_type     = "DEFAULT"

  freeform_tags = var.labels
}

resource "oci_kms_key" "main" {
  compartment_id = var.oci_compartment_id
  display_name   = "${var.prefix}master-key"
  management_endpoint = oci_kms_vault.main.management_endpoint

  key_shape {
    algorithm = "AES"
    length    = 32
  }

  freeform_tags = var.labels
}

# --- IAM: Dynamic Group + Instance Principal ---
resource "oci_identity_dynamic_group" "infra_instances" {
  compartment_id = var.oci_tenancy_id
  name           = "${var.prefix}infra-instances"
  description    = "Dynamic group for all E2B infrastructure instances"
  matching_rule  = "ALL {instance.compartment.id = '${var.oci_compartment_id}'}"

  freeform_tags = var.labels
}

# Policy granting instance principal permissions
resource "oci_identity_policy" "infra_instances" {
  compartment_id = var.oci_tenancy_id
  name           = "${var.prefix}infra-instances-policy"
  description    = "Allow E2B infra instances to manage resources"

  statements = [
    "Allow dynamic-group ${oci_identity_dynamic_group.infra_instances.name} to manage objects in compartment id ${var.oci_compartment_id}",
    "Allow dynamic-group ${oci_identity_dynamic_group.infra_instances.name} to read buckets in compartment id ${var.oci_compartment_id}",
    "Allow dynamic-group ${oci_identity_dynamic_group.infra_instances.name} to use secret-family in compartment id ${var.oci_compartment_id}",
    "Allow dynamic-group ${oci_identity_dynamic_group.infra_instances.name} to read repos in compartment id ${var.oci_compartment_id}",
    "Allow dynamic-group ${oci_identity_dynamic_group.infra_instances.name} to manage repos in compartment id ${var.oci_compartment_id}",
    "Allow dynamic-group ${oci_identity_dynamic_group.infra_instances.name} to use instances in compartment id ${var.oci_compartment_id}",
    "Allow dynamic-group ${oci_identity_dynamic_group.infra_instances.name} to use vnics in compartment id ${var.oci_compartment_id}",
    "Allow dynamic-group ${oci_identity_dynamic_group.infra_instances.name} to use subnets in compartment id ${var.oci_compartment_id}",
    "Allow dynamic-group ${oci_identity_dynamic_group.infra_instances.name} to use network-security-groups in compartment id ${var.oci_compartment_id}",
  ]
}

# --- Secrets ---
resource "oci_vault_secret" "cloudflare_api_token" {
  compartment_id = var.oci_compartment_id
  vault_id       = oci_kms_vault.main.id
  key_id         = oci_kms_key.main.id
  secret_name    = "${var.prefix}cloudflare-api-token"

  secret_content {
    content_type = "BASE64"
    content      = base64encode(" ")
  }

  lifecycle {
    ignore_changes = [secret_content]
  }
}

resource "oci_vault_secret" "consul_acl_token" {
  compartment_id = var.oci_compartment_id
  vault_id       = oci_kms_vault.main.id
  key_id         = oci_kms_key.main.id
  secret_name    = "${var.prefix}consul-secret-id"

  secret_content {
    content_type = "BASE64"
    content      = base64encode(random_uuid.consul_acl_token.result)
  }
}

resource "random_uuid" "consul_acl_token" {}

resource "oci_vault_secret" "nomad_acl_token" {
  compartment_id = var.oci_compartment_id
  vault_id       = oci_kms_vault.main.id
  key_id         = oci_kms_key.main.id
  secret_name    = "${var.prefix}nomad-secret-id"

  secret_content {
    content_type = "BASE64"
    content      = base64encode(random_uuid.nomad_acl_token.result)
  }
}

resource "random_uuid" "nomad_acl_token" {}

resource "oci_vault_secret" "grafana_api_key" {
  compartment_id = var.oci_compartment_id
  vault_id       = oci_kms_vault.main.id
  key_id         = oci_kms_key.main.id
  secret_name    = "${var.prefix}grafana-api-key"

  secret_content {
    content_type = "BASE64"
    content      = base64encode(" ")
  }

  lifecycle {
    ignore_changes = [secret_content]
  }
}

resource "oci_vault_secret" "launch_darkly_api_key" {
  compartment_id = var.oci_compartment_id
  vault_id       = oci_kms_vault.main.id
  key_id         = oci_kms_key.main.id
  secret_name    = "${var.prefix}launch-darkly-api-key"

  secret_content {
    content_type = "BASE64"
    content      = base64encode(" ")
  }

  lifecycle {
    ignore_changes = [secret_content]
  }
}

resource "oci_vault_secret" "analytics_collector_host" {
  compartment_id = var.oci_compartment_id
  vault_id       = oci_kms_vault.main.id
  key_id         = oci_kms_key.main.id
  secret_name    = "${var.prefix}analytics-collector-host"

  secret_content {
    content_type = "BASE64"
    content      = base64encode(" ")
  }

  lifecycle {
    ignore_changes = [secret_content]
  }
}

resource "oci_vault_secret" "analytics_collector_api_token" {
  compartment_id = var.oci_compartment_id
  vault_id       = oci_kms_vault.main.id
  key_id         = oci_kms_key.main.id
  secret_name    = "${var.prefix}analytics-collector-api-token"

  secret_content {
    content_type = "BASE64"
    content      = base64encode(" ")
  }

  lifecycle {
    ignore_changes = [secret_content]
  }
}

resource "oci_vault_secret" "routing_domains" {
  compartment_id = var.oci_compartment_id
  vault_id       = oci_kms_vault.main.id
  key_id         = oci_kms_key.main.id
  secret_name    = "${var.prefix}routing-domains"

  secret_content {
    content_type = "BASE64"
    content      = base64encode(jsonencode([]))
  }

  lifecycle {
    ignore_changes = [secret_content]
  }
}

resource "oci_vault_secret" "notification_email" {
  compartment_id = var.oci_compartment_id
  vault_id       = oci_kms_vault.main.id
  key_id         = oci_kms_key.main.id
  secret_name    = "${var.prefix}security-notification-email"

  secret_content {
    content_type = "BASE64"
    content      = base64encode("placeholder@example.com")
  }
}

resource "oci_vault_secret" "redis_tls_ca_base64" {
  compartment_id = var.oci_compartment_id
  vault_id       = oci_kms_vault.main.id
  key_id         = oci_kms_key.main.id
  secret_name    = "${var.prefix}redis-tls-ca-base64"

  secret_content {
    content_type = "BASE64"
    content      = base64encode(" ")
  }

  lifecycle {
    ignore_changes = [secret_content]
  }
}

# --- OCIR: Container Registry ---
resource "oci_artifacts_container_repository" "orchestration" {
  compartment_id = var.oci_compartment_id
  display_name   = "e2b-orchestration"
  is_public      = false
}

resource "oci_artifacts_container_repository" "custom_environments" {
  compartment_id = var.oci_compartment_id
  display_name   = "${var.prefix}custom-environments"
  is_public      = false
}

# --- Object Storage Buckets ---
locals {
  bucket_namespace = data.oci_objectstorage_namespace.main.namespace
}

data "oci_objectstorage_namespace" "main" {
  compartment_id = var.oci_compartment_id
}

resource "oci_objectstorage_bucket" "loki_storage" {
  compartment_id = var.oci_compartment_id
  namespace      = local.bucket_namespace
  name           = "${var.prefix}loki-storage"
  access_type    = "NoPublicAccess"
  storage_tier   = "Standard"

  freeform_tags = var.labels
}

resource "oci_objectstorage_object_lifecycle_policy" "loki_lifecycle" {
  namespace = local.bucket_namespace
  bucket    = oci_objectstorage_bucket.loki_storage.name

  rules {
    name      = "delete-after-8-days"
    action    = "DELETE"
    is_enabled = true
    time_amount = 8
    time_unit   = "DAYS"
    target      = "objects"
  }
}

resource "oci_objectstorage_bucket" "envs_docker_context" {
  compartment_id = var.oci_compartment_id
  namespace      = local.bucket_namespace
  name           = "${var.prefix}envs-docker-context"
  access_type    = "NoPublicAccess"
  storage_tier   = "Standard"

  freeform_tags = var.labels
}

resource "oci_objectstorage_bucket" "setup_bucket" {
  compartment_id = var.oci_compartment_id
  namespace      = local.bucket_namespace
  name           = "${var.prefix}instance-setup"
  access_type    = "NoPublicAccess"
  storage_tier   = "Standard"

  freeform_tags = var.labels
}

resource "oci_objectstorage_bucket" "fc_kernels" {
  compartment_id = var.oci_compartment_id
  namespace      = local.bucket_namespace
  name           = "${var.prefix}fc-kernels"
  access_type    = "NoPublicAccess"
  storage_tier   = "Standard"

  freeform_tags = var.labels
}

resource "oci_objectstorage_bucket" "fc_versions" {
  compartment_id = var.oci_compartment_id
  namespace      = local.bucket_namespace
  name           = "${var.prefix}fc-versions"
  access_type    = "NoPublicAccess"
  storage_tier   = "Standard"

  freeform_tags = var.labels
}

resource "oci_objectstorage_bucket" "fc_env_pipeline" {
  compartment_id = var.oci_compartment_id
  namespace      = local.bucket_namespace
  name           = "${var.prefix}fc-env-pipeline"
  access_type    = "NoPublicAccess"
  storage_tier   = "Standard"

  freeform_tags = var.labels
}

resource "oci_objectstorage_bucket" "clickhouse_backups" {
  compartment_id = var.oci_compartment_id
  namespace      = local.bucket_namespace
  name           = "${var.prefix}clickhouse-backups"
  access_type    = "NoPublicAccess"
  storage_tier   = "Standard"

  freeform_tags = var.labels
}

resource "oci_objectstorage_object_lifecycle_policy" "clickhouse_lifecycle" {
  namespace = local.bucket_namespace
  bucket    = oci_objectstorage_bucket.clickhouse_backups.name

  rules {
    name      = "delete-after-30-days"
    action    = "DELETE"
    is_enabled = true
    time_amount = 30
    time_unit   = "DAYS"
    target      = "objects"
  }
}

resource "oci_objectstorage_bucket" "fc_templates" {
  compartment_id = var.oci_compartment_id
  namespace      = local.bucket_namespace
  name           = var.template_bucket_name != "" ? var.template_bucket_name : "${var.prefix}fc-templates"
  access_type    = "NoPublicAccess"
  storage_tier   = "Standard"
  auto_tiering   = "InfrequentAccess"

  freeform_tags = var.labels
}

resource "oci_objectstorage_bucket" "fc_build_cache" {
  compartment_id = var.oci_compartment_id
  namespace      = local.bucket_namespace
  name           = "${var.prefix}fc-build-cache"
  access_type    = "NoPublicAccess"
  storage_tier   = "Standard"
  auto_tiering   = "InfrequentAccess"

  freeform_tags = var.labels
}
