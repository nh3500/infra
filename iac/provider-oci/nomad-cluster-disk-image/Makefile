ENV := $(shell cat ../../../.last_used_env || echo "not-set")
-include ../../../.env.${ENV}

OCI_NAMESPACE := $(shell oci os ns get --query 'data' --raw-output 2>/dev/null || echo "not-set")
S3_ENDPOINT := https://$(OCI_NAMESPACE).compat.objectstorage.$(OCI_REGION).oraclecloud.com

tf_vars := TF_VAR_oci_compartment_id=$(OCI_COMPARTMENT_ID) \
	TF_VAR_oci_region=$(OCI_REGION) \
	TF_VAR_oci_availability_domain=$(OCI_AVAILABILITY_DOMAIN)

backend_config := \
	-backend-config="bucket=$(TERRAFORM_STATE_BUCKET)" \
	-backend-config="key=terraform/cluster-disk-image/state" \
	-backend-config="region=$(OCI_REGION)" \
	-backend-config="endpoint=$(S3_ENDPOINT)" \
	-backend-config="skip_region_validation=true" \
	-backend-config="skip_credentials_validation=true" \
	-backend-config="skip_metadata_api_check=true" \
	-backend-config="force_path_style=true" \
	-backend-config="use_path_style=true"

init:
	packer init -upgrade .

build:
	terraform init -input=false -reconfigure $(backend_config)
	$(tf_vars) terraform apply -auto-approve -input=false -compact-warnings
	packer build \
		-var "oci_compartment_id=$(OCI_COMPARTMENT_ID)" \
		-var "oci_availability_domain=$(OCI_AVAILABILITY_DOMAIN)" \
		-var "packer_subnet_id=$$(terraform output -raw packer_subnet_id)" \
		.

format:
	packer fmt .
