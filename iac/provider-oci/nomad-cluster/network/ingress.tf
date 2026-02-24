# ============================================================
# OCI Load Balancer + Backend Sets + Routing
# Replaces GCP global LB + URL map + forwarding rules
# ============================================================

# --- Cloudflare DNS ---
data "oci_vault_secret" "cloudflare_api_token" {
  secret_id = var.cloudflare_api_token
}

data "oci_secrets_secretbundle" "cloudflare_api_token" {
  secret_id = data.oci_vault_secret.cloudflare_api_token.id
}

provider "cloudflare" {
  api_token = base64decode(data.oci_secrets_secretbundle.cloudflare_api_token.secret_bundle_content[0].content)
}

locals {
  domain_map   = { for d in var.additional_domains : replace(d, ".", "-") => d }
  parts        = split(".", var.domain_name)
  is_subdomain = length(local.parts) > 2
  subdomain    = local.is_subdomain ? join(".", slice(local.parts, 0, length(local.parts) - 2)) : ""
  root_domain  = local.is_subdomain ? join(".", slice(local.parts, length(local.parts) - 2, length(local.parts))) : var.domain_name
}

data "cloudflare_zone" "domain" {
  name = local.root_domain
}

resource "cloudflare_record" "a_star" {
  zone_id = data.cloudflare_zone.domain.id
  name    = local.is_subdomain ? "*.${local.subdomain}" : "*"
  value   = oci_load_balancer_load_balancer.main.ip_address_details[0].ip_address
  type    = "A"
  comment = "OCI LB"
}

data "cloudflare_zone" "domains_additional" {
  for_each = local.domain_map
  name     = each.value
}

resource "cloudflare_record" "a_star_additional" {
  for_each = local.domain_map
  zone_id  = data.cloudflare_zone.domains_additional[each.key].id
  name     = "*"
  value    = oci_load_balancer_load_balancer.main.ip_address_details[0].ip_address
  type     = "A"
  comment  = "OCI LB"
}

# --- OCI Load Balancer ---
resource "oci_load_balancer_load_balancer" "main" {
  compartment_id = var.oci_compartment_id
  display_name   = "${var.prefix}lb"
  shape          = "flexible"

  shape_details {
    minimum_bandwidth_in_mbps = 10
    maximum_bandwidth_in_mbps = 100
  }

  subnet_ids                 = [oci_core_subnet.public.id]
  is_private                 = false
  network_security_group_ids = [oci_core_network_security_group.lb.id]

  freeform_tags = var.labels
}

# --- TLS: Cloudflare Origin CA Certificate ---
# Cloudflare is already the CDN/proxy — Origin CA is sufficient (trusted only by CF edge).
# 15-year validity eliminates renewal automation entirely.

resource "tls_private_key" "origin" {
  algorithm = "RSA"
  rsa_bits  = 2048
}

resource "tls_cert_request" "origin" {
  private_key_pem = tls_private_key.origin.private_key_pem
  subject {
    common_name  = var.domain_name
    organization = "Entrydesk"
  }
}

resource "cloudflare_origin_ca_certificate" "lb" {
  csr                = tls_cert_request.origin.cert_request_pem
  hostnames          = [var.domain_name, "*.${var.domain_name}"]
  request_type       = "origin-rsa"
  requested_validity = 5475 # 15 years
}

resource "oci_load_balancer_certificate" "origin_ca" {
  certificate_name   = "${var.prefix}origin-ca"
  load_balancer_id   = oci_load_balancer_load_balancer.main.id
  public_certificate = cloudflare_origin_ca_certificate.lb.certificate
  private_key        = tls_private_key.origin.private_key_pem

  # ca_certificate intentionally omitted — Cloudflare Origin CA root
  # cannot be imported into OCI, and is not needed for TLS termination.

  lifecycle {
    create_before_destroy = true
  }
}

# --- Backend Sets ---
resource "oci_load_balancer_backend_set" "api" {
  load_balancer_id = oci_load_balancer_load_balancer.main.id
  name             = "api-backend"
  policy           = "ROUND_ROBIN"

  health_checker {
    protocol          = "HTTP"
    port              = var.api_port.port
    url_path          = var.api_port.health_path
    interval_ms       = 5000
    timeout_in_millis = 3000
    retries           = 3
  }
}

resource "oci_load_balancer_backend_set" "session" {
  load_balancer_id = oci_load_balancer_load_balancer.main.id
  name             = "session-backend"
  policy           = "ROUND_ROBIN"

  health_checker {
    protocol          = "HTTP"
    port              = var.client_proxy_health_port.port
    url_path          = var.client_proxy_health_port.path
    interval_ms       = 5000
    timeout_in_millis = 3000
    retries           = 3
  }
}

resource "oci_load_balancer_backend_set" "docker_reverse_proxy" {
  load_balancer_id = oci_load_balancer_load_balancer.main.id
  name             = "docker-reverse-proxy-backend"
  policy           = "ROUND_ROBIN"

  health_checker {
    protocol          = "HTTP"
    port              = var.docker_reverse_proxy_port.port
    url_path          = var.docker_reverse_proxy_port.health_path
    interval_ms       = 5000
    timeout_in_millis = 3000
    retries           = 3
  }
}

resource "oci_load_balancer_backend_set" "nomad" {
  load_balancer_id = oci_load_balancer_load_balancer.main.id
  name             = "nomad-backend"
  policy           = "ROUND_ROBIN"

  health_checker {
    protocol          = "HTTP"
    port              = var.nomad_port
    url_path          = "/v1/status/peers"
    interval_ms       = 5000
    timeout_in_millis = 3000
    retries           = 3
  }
}

# --- Hostname Routing Rule Set ---
resource "oci_load_balancer_rule_set" "host_routing" {
  load_balancer_id = oci_load_balancer_load_balancer.main.id
  name             = "host-routing"

  items {
    action = "ADD_HTTP_REQUEST_HEADER"
    header = "X-Forwarded-Proto"
    value  = "https"
  }
}

# --- Listener (HTTPS on 443) ---
resource "oci_load_balancer_listener" "https" {
  load_balancer_id         = oci_load_balancer_load_balancer.main.id
  name                     = "https-listener"
  default_backend_set_name = oci_load_balancer_backend_set.nomad.name
  port                     = 443
  protocol                 = "HTTP"

  ssl_configuration {
    certificate_name        = oci_load_balancer_certificate.origin_ca.certificate_name
    verify_peer_certificate = false
    protocols               = ["TLSv1.2", "TLSv1.3"]
    cipher_suite_name       = "oci-default-ssl-cipher-suite-v1"
  }

  hostname_names = [
    oci_load_balancer_hostname.api.name,
    oci_load_balancer_hostname.docker.name,
    oci_load_balancer_hostname.nomad.name,
    oci_load_balancer_hostname.wildcard.name,
  ]

  rule_set_names = [oci_load_balancer_rule_set.host_routing.name]
}

# --- Hostnames for routing ---
resource "oci_load_balancer_hostname" "api" {
  load_balancer_id = oci_load_balancer_load_balancer.main.id
  name             = "api-hostname"
  hostname         = "api.${var.domain_name}"
}

resource "oci_load_balancer_hostname" "docker" {
  load_balancer_id = oci_load_balancer_load_balancer.main.id
  name             = "docker-hostname"
  hostname         = "docker.${var.domain_name}"
}

resource "oci_load_balancer_hostname" "nomad" {
  load_balancer_id = oci_load_balancer_load_balancer.main.id
  name             = "nomad-hostname"
  hostname         = "nomad.${var.domain_name}"
}

resource "oci_load_balancer_hostname" "wildcard" {
  load_balancer_id = oci_load_balancer_load_balancer.main.id
  name             = "wildcard-hostname"
  hostname         = "*.${var.domain_name}"
}

# --- Routing Policies ---
resource "oci_load_balancer_load_balancer_routing_policy" "main" {
  load_balancer_id                  = oci_load_balancer_load_balancer.main.id
  condition_language_version = "V1"
  name                              = "host-based-routing"

  rules {
    name      = "api-route"
    condition = "any(http.request.headers[(i 'host')] eq (i 'api.${var.domain_name}'))"
    actions {
      name             = "FORWARD_TO_BACKENDSET"
      backend_set_name = oci_load_balancer_backend_set.api.name
    }
  }

  rules {
    name      = "docker-route"
    condition = "any(http.request.headers[(i 'host')] eq (i 'docker.${var.domain_name}'))"
    actions {
      name             = "FORWARD_TO_BACKENDSET"
      backend_set_name = oci_load_balancer_backend_set.docker_reverse_proxy.name
    }
  }

  rules {
    name      = "nomad-route"
    condition = "any(http.request.headers[(i 'host')] eq (i 'nomad.${var.domain_name}'))"
    actions {
      name             = "FORWARD_TO_BACKENDSET"
      backend_set_name = oci_load_balancer_backend_set.nomad.name
    }
  }

  rules {
    name      = "session-route"
    condition = "any(http.request.url eq (i '/'))"
    actions {
      name             = "FORWARD_TO_BACKENDSET"
      backend_set_name = oci_load_balancer_backend_set.session.name
    }
  }
}
