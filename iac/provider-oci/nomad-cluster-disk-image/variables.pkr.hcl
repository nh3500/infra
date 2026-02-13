variable "oci_compartment_id" {
  type = string
}

variable "oci_availability_domain" {
  type = string
}

variable "packer_subnet_id" {
  type = string
}

variable "consul_version" {
  type    = string
  default = "1.16.2"
}

variable "nomad_version" {
  type    = string
  default = "1.6.2"
}

variable "vault_version" {
  type    = string
  default = "1.20.3"
}
