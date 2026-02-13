output "shared_chunk_cache_path" {
  value = var.filestore_cache_enabled ? "${local.nfs_mount_path}/${local.nfs_mount_subdir}" : ""
}

output "private_subnet_id" {
  value = module.network.private_subnet_id
}

output "public_subnet_id" {
  value = module.network.public_subnet_id
}

output "vcn_id" {
  value = module.network.vcn_id
}

output "cluster_nsg_id" {
  value = module.network.cluster_nsg_id
}
