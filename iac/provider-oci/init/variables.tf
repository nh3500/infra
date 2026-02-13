variable "prefix" {
  type = string
}

variable "labels" {
  description = "Freeform tags to attach to resources"
  type        = map(string)
}

variable "oci_compartment_id" {
  description = "The OCI compartment OCID"
  type        = string
}

variable "oci_region" {
  type = string
}

variable "oci_tenancy_id" {
  description = "The OCI tenancy OCID (needed for IAM policies)"
  type        = string
}

variable "template_bucket_name" {
  type        = string
  description = "The name of the FC template bucket"
  default     = ""
}
