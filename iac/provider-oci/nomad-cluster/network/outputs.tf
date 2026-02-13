output "vcn_id" {
  value = oci_core_vcn.main.id
}

output "public_subnet_id" {
  value = oci_core_subnet.public.id
}

output "private_subnet_id" {
  value = oci_core_subnet.private.id
}

output "cluster_nsg_id" {
  value = oci_core_network_security_group.cluster.id
}

output "lb_nsg_id" {
  value = oci_core_network_security_group.lb.id
}

output "lb_id" {
  value = oci_load_balancer_load_balancer.main.id
}

output "lb_ip" {
  value = oci_load_balancer_load_balancer.main.ip_address_details[0].ip_address
}

output "api_backend_set_name" {
  value = oci_load_balancer_backend_set.api.name
}

output "session_backend_set_name" {
  value = oci_load_balancer_backend_set.session.name
}

output "nomad_backend_set_name" {
  value = oci_load_balancer_backend_set.nomad.name
}

output "docker_reverse_proxy_backend_set_name" {
  value = oci_load_balancer_backend_set.docker_reverse_proxy.name
}
