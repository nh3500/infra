ENV := $(shell cat ../../.last_used_env || echo "not-set")
ENV_FILE := ../../.env.${ENV}

-include ${ENV_FILE}

TF := $(shell which terraform)

# OCI Object Storage has S3-compatible API — use it as Terraform backend
OCI_NAMESPACE := $(shell oci os ns get --query 'data' --raw-output 2>/dev/null || echo "not-set")
TERRAFORM_STATE_BUCKET ?= $(PREFIX)terraform-state
TERRAFORM_STATE_KEY := terraform/orchestration/state

# OCI S3-compat endpoint
S3_ENDPOINT := https://$(OCI_NAMESPACE).compat.objectstorage.$(OCI_REGION).oraclecloud.com

backend_config := \
	-backend-config="bucket=$(TERRAFORM_STATE_BUCKET)" \
	-backend-config="key=$(TERRAFORM_STATE_KEY)" \
	-backend-config="region=$(OCI_REGION)" \
	-backend-config="endpoint=$(S3_ENDPOINT)" \
	-backend-config="skip_region_validation=true" \
	-backend-config="skip_credentials_validation=true" \
	-backend-config="skip_metadata_api_check=true" \
	-backend-config="force_path_style=true" \
	-backend-config="use_path_style=true"

define tfvar
$(if $(value $(strip $(1))), TF_VAR_$(shell echo $(strip $(1)) | tr A-Z a-z)=$($(strip $(1))))
endef

tf_vars := 	TF_VAR_environment=$(TERRAFORM_ENVIRONMENT) \
	$(call tfvar, OCI_COMPARTMENT_ID) \
	$(call tfvar, OCI_REGION) \
	$(call tfvar, OCI_AVAILABILITY_DOMAIN) \
	$(call tfvar, OCI_TENANCY_ID) \
	$(call tfvar, CLIENT_MACHINE_TYPE) \
	$(call tfvar, CLIENT_CLUSTER_SIZE) \
	$(call tfvar, CLIENT_CLUSTER_SIZE_MAX) \
	$(call tfvar, CLIENT_CLUSTER_AUTOSCALING_CPU_TARGET) \
	$(call tfvar, CLIENT_CLUSTER_AUTOSCALING_MEMORY_TARGET) \
	$(call tfvar, CLIENT_CLUSTER_CACHE_DISK_SIZE_GB) \
	$(call tfvar, CLIENT_CLUSTER_CACHE_DISK_COUNT) \
	$(call tfvar, API_MACHINE_TYPE) \
	$(call tfvar, API_CLUSTER_SIZE) \
	$(call tfvar, BUILD_MACHINE_TYPE) \
	$(call tfvar, BUILD_CLUSTER_SIZE) \
	$(call tfvar, BUILD_CLUSTER_ROOT_DISK_SIZE_GB) \
	$(call tfvar, BUILD_CLUSTER_CACHE_DISK_SIZE_GB) \
	$(call tfvar, BUILD_CLUSTER_CACHE_DISK_COUNT) \
	$(call tfvar, SERVER_MACHINE_TYPE) \
	$(call tfvar, SERVER_CLUSTER_SIZE) \
	$(call tfvar, CLICKHOUSE_CLUSTER_SIZE) \
	$(call tfvar, CLICKHOUSE_MACHINE_TYPE) \
	$(call tfvar, LOKI_MACHINE_TYPE) \
	$(call tfvar, LOKI_CLUSTER_SIZE) \
	$(call tfvar, DOMAIN_NAME) \
	$(call tfvar, PREFIX) \
	$(call tfvar, ALLOW_SANDBOX_INTERNET) \
	$(call tfvar, API_RESOURCES_CPU_COUNT) \
	$(call tfvar, API_RESOURCES_MEMORY_MB) \
	$(call tfvar, INGRESS_COUNT) \
	$(call tfvar, CLIENT_PROXY_COUNT) \
	$(call tfvar, CLIENT_PROXY_RESOURCES_CPU_COUNT) \
	$(call tfvar, CLIENT_PROXY_RESOURCES_MEMORY_MB) \
	$(call tfvar, CLICKHOUSE_RESOURCES_CPU_COUNT) \
	$(call tfvar, CLICKHOUSE_RESOURCES_MEMORY_MB) \
	$(call tfvar, CLIENT_PROXY_UPDATE_MAX_PARALLEL) \
	$(call tfvar, LOKI_RESOURCES_CPU_COUNT) \
	$(call tfvar, LOKI_RESOURCES_MEMORY_MB) \
	$(call tfvar, OTEL_TRACING_PRINT) \
	$(call tfvar, OTEL_COLLECTOR_RESOURCES_CPU_COUNT) \
	$(call tfvar, OTEL_COLLECTOR_RESOURCES_MEMORY_MB) \
	$(call tfvar, TEMPLATE_BUCKET_NAME) \
	$(call tfvar, ENVD_TIMEOUT) \
	$(call tfvar, REDIS_MANAGED) \
	$(call tfvar, FILESTORE_CACHE_ENABLED) \
	$(call tfvar, FILESTORE_CACHE_CAPACITY_GB) \
	$(call tfvar, REMOTE_REPOSITORY_ENABLED) \
	$(call tfvar, SERVER_OCPUS) \
	$(call tfvar, SERVER_MEMORY_GB) \
	$(call tfvar, API_OCPUS) \
	$(call tfvar, API_MEMORY_GB) \
	$(call tfvar, CLIENT_OCPUS) \
	$(call tfvar, CLIENT_MEMORY_GB) \
	$(call tfvar, BUILD_OCPUS) \
	$(call tfvar, BUILD_MEMORY_GB) \
	$(call tfvar, SSH_PUBLIC_KEY)

.PHONY: init
init:
	@ printf "Initializing Terraform for env: `tput setaf 2``tput bold`$(ENV)`tput sgr0`\n\n"
	# Create state bucket in OCI Object Storage
	oci os bucket create --compartment-id $(OCI_COMPARTMENT_ID) --name $(TERRAFORM_STATE_BUCKET) --storage-tier Standard 2>/dev/null || true

	$(TF) init -input=false -reconfigure $(backend_config)
	$(tf_vars) $(TF) apply -target=module.init -auto-approve -input=false -compact-warnings

	# Build disk image
	TERRAFORM_STATE_BUCKET="$(TERRAFORM_STATE_BUCKET)" $(MAKE) -C nomad-cluster-disk-image init build

	# Login to OCIR
	oci artifacts container repository list --compartment-id $(OCI_COMPARTMENT_ID) > /dev/null

.PHONY: switch
switch:
	@ printf "Switching Terraform backend for different env ${ENV}\n"
	$(TF) init -input=false -upgrade -reconfigure $(backend_config)

.PHONY: destroy
destroy:
	@ printf "Destroying Terraform for env: `tput setaf 2``tput bold`$(ENV)`tput sgr0`\n\n"
	@ $(tf_vars) $(TF) destroy

.PHONY: plan
plan:
	@ printf "Planning Terraform for env: `tput setaf 2``tput bold`$(ENV)`tput sgr0`\n\n"
	@ $(TF) fmt -recursive
	@ $(tf_vars) $(TF) plan -out=.tfplan.$(ENV) -compact-warnings

.PHONY: plan-only-jobs
plan-only-jobs:
	@ printf "Planning Terraform for env: `tput setaf 2``tput bold`$(ENV)`tput sgr0`\n\n"
	$(TF) fmt -recursive
	@ $(tf_vars) $(TF) plan -out=.tfplan.$(ENV) -compact-warnings -target=module.nomad

.PHONY: plan-only-jobs/%
plan-only-jobs/%:
	@ printf "Planning Terraform for env: `tput setaf 2``tput bold`$(ENV)`tput sgr0`\n\n"
	$(TF) fmt -recursive
	@ $(tf_vars) $(TF) plan -out=.tfplan.$(ENV) -compact-warnings -target=module.nomad.nomad_job.$$(echo "$(notdir $@)" | tr '-' '_');

.PHONY: plan-without-jobs
plan-without-jobs:
	@ printf "Planning Terraform for env: `tput setaf 2``tput bold`$(ENV)`tput sgr0`\n\n"
	$(eval TARGET := $(shell cat main.tf | grep "^module" | awk '{print $$2}' | tr ' ' '\n' | grep -v -e "nomad" | awk '{print "-target=module." $$0 ""}' | xargs))
	$(tf_vars) \
	$(TF) plan \
	-out=.tfplan.$(ENV) \
	-input=false \
	-compact-warnings \
	-parallelism=20 \
	$(TARGET)

.PHONY: apply
apply:
	@ printf "Applying Terraform for env: `tput setaf 2``tput bold`$(ENV)`tput sgr0`\n\n"
	$(tf_vars) \
	$(TF) apply \
	-auto-approve \
	-input=false \
	-compact-warnings \
	-parallelism=20 \
	.tfplan.$(ENV)
	@ rm .tfplan.$(ENV)

.PHONY: import
import:
	@ printf "Importing resources for env: `tput setaf 2``tput bold`$(ENV)`tput sgr0`\n\n"
	$(tf_vars) $(TF) import "$(TARGET)" "$(ID)" -no-color

.PHONY: provider-login
provider-login:
	oci session authenticate --region $(OCI_REGION)
	# Login to OCIR container registry
	docker login $(OCI_REGION).ocir.io
