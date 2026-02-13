packer {
  required_version = ">=1.8.4"
  required_plugins {
    oracle = {
      version = ">= 1.0.3"
      source  = "github.com/hashicorp/oracle"
    }
  }
}

source "oracle-oci" "orch" {
  compartment_ocid = var.oci_compartment_id
  availability_domain = var.oci_availability_domain

  # Intel shape for nested virt support in the image
  shape = "VM.Standard3.Flex"
  shape_config {
    ocpus         = 2
    memory_in_gbs = 16
  }

  base_image_filter {
    operating_system         = "Canonical Ubuntu"
    operating_system_version = "22.04"
  }

  image_name        = "e2b-orch-${formatdate("YYYY-MM-DD-hh-mm-ss", timestamp())}"
  image_compartment_ocid = var.oci_compartment_id

  subnet_ocid = var.packer_subnet_id

  ssh_username = "ubuntu"
  use_free_tier = false
}

build {
  sources = ["source.oracle-oci.orch"]

  provisioner "file" {
    source      = "${path.root}/../../provider-gcp/nomad-cluster-disk-image/setup/supervisord.conf"
    destination = "/tmp/supervisord.conf"
  }

  provisioner "file" {
    source      = "${path.root}/../../provider-gcp/nomad-cluster-disk-image/setup"
    destination = "/tmp"
  }

  provisioner "file" {
    source      = "${path.root}/../../provider-gcp/nomad-cluster-disk-image/setup/daemon.json"
    destination = "/tmp/daemon.json"
  }

  provisioner "file" {
    source      = "${path.root}/../../provider-gcp/nomad-cluster-disk-image/setup/limits.conf"
    destination = "/tmp/limits.conf"
  }

  # Install Docker
  provisioner "shell" {
    inline = [
      "sudo mkdir -p /etc/docker",
      "sudo mv /tmp/daemon.json /etc/docker/daemon.json",
      "sudo curl -fsSL https://get.docker.com -o get-docker.sh",
      "sudo sh get-docker.sh",
    ]
  }

  # Install OCI CLI (replaces gcsfuse/gcloud)
  provisioner "shell" {
    inline = [
      "sudo apt-get update",
      "sudo apt-get install -y python3-pip",
      "pip3 install oci-cli",
    ]
  }

  provisioner "shell" {
    inline = [
      "sudo apt-get update",
      "sudo apt-get install -y unzip jq net-tools qemu-utils make build-essential openssh-client openssh-server nfs-common",
    ]
  }

  provisioner "shell" {
    inline = [
      "sudo snap install go --classic"
    ]
  }

  provisioner "shell" {
    inline = [
      "sudo systemctl start docker",
      "sudo usermod -aG docker $USER",
    ]
  }

  provisioner "shell" {
    inline = [
      "sudo mkdir -p /opt/gruntwork",
      "git clone --branch v0.1.3 https://github.com/gruntwork-io/bash-commons.git /tmp/bash-commons",
      "sudo cp -r /tmp/bash-commons/modules/bash-commons/src /opt/gruntwork/bash-commons",
    ]
  }

  provisioner "shell" {
    script          = "${path.root}/../../provider-gcp/nomad-cluster-disk-image/setup/install-consul.sh"
    execute_command = "chmod +x {{ .Path }}; {{ .Vars }} {{ .Path }} --version ${var.consul_version}"
  }

  provisioner "shell" {
    script          = "${path.root}/../../provider-gcp/nomad-cluster-disk-image/setup/install-nomad.sh"
    execute_command = "chmod +x {{ .Path }}; {{ .Vars }} {{ .Path }} --version ${var.nomad_version}"
  }

  provisioner "shell" {
    script          = "${path.root}/../../provider-gcp/nomad-cluster-disk-image/setup/install-vault.sh"
    execute_command = "chmod +x {{ .Path }}; {{ .Vars }} {{ .Path }} --version ${var.vault_version}"
  }

  provisioner "shell" {
    inline = [
      "sudo mkdir -p /opt/nomad/plugins",
    ]
  }

  provisioner "shell" {
    inline = [
      # Increase the maximum number of open files
      "sudo mv /tmp/limits.conf /etc/security/limits.conf",
      # Increase the maximum number of connections by 4x
      "echo 'net.netfilter.nf_conntrack_max = 2097152' | sudo tee -a /etc/sysctl.conf",
    ]
  }
}
