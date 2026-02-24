# E2B GCP → OCI Migration Analysis

> **Source**: `nh3500-team/infra` branch `feat/provider-oci` (commit `c66da580`, 2026-02-13)
> **Repo**: Fork of `e2b-dev/infra` — self-hosted E2B sandbox infrastructure
> **Consumer**: EntryDesk (`Dcard/EntryDesk-E2b`)

---

## 1. Current GCP Deployment (EntryDesk-E2b)

**GCP Project**: `entrydesk-e2b-production`
**Region**: `asia-east1` (Taiwan)
**Domain**: `sandbox.entrydesk.com`

### Node Pools

| Pool | Machine Type | Size | 用途 |
|---|---|---|---|
| Client (orchestrator) | n2-standard-4 | 1–3 (autoscale, CPU > 60%) | 跑 Firecracker microVM |
| Server (Nomad/Consul) | e2-standard-2 | 3 | 控制平面 (HA) |
| API | e2-standard-4 | 1 | REST API + DB migrations |
| Build | n2-standard-4 | 1 | Template 建置 |
| ClickHouse | e2-standard-4 | **0** (disabled) | Analytics (未使用) |

### GCP Services Used

| Service | 用途 |
|---|---|
| Compute Engine (MIG) | 所有 node pool 的 VM |
| GCS | Template bucket, FC kernels/versions, env pipeline, docker contexts, Loki, ClickHouse backups |
| Cloud SQL (PostgreSQL) | 主資料庫 |
| Secret Manager | DB conn string, Cloudflare token, Supabase JWT, API secrets |
| Load Balancer (L7) | URL map routing (api.*, docker.*, nomad.*, wildcard) |
| Filestore | NFS shared cache (disabled, `FILESTORE_CACHE_ENABLED=false`) |
| Persistent Disk (pd-balanced) | Boot + cache disks |

### Key Config

```
MIN_CPU_PLATFORM="Intel Ice Lake"
CLIENT_CLUSTER_AUTOSCALING_MEMORY_TARGET=85
SANDBOX_ACCESS_TOKEN_HASH_SEED=qrabxyzmncdkljstuopvwefghi
```

---

## 2. OCI Provider Implementation (feat/provider-oci)

### 2.1 Architecture Overview

```
iac/provider-oci/
├── main.tf                      # Top-level: OCI Vault secrets, module wiring
├── variables.tf                 # All input vars (OCI-specific + shared)
├── Makefile                     # OCI CLI + S3-compat backend
├── init/
│   ├── main.tf                  # Vault, IAM dynamic group, Object Storage buckets, OCIR
│   ├── outputs.tf
│   └── variables.tf
├── nomad-cluster/
│   ├── main.tf                  # Consul gossip key, network module, filestore, image lookup
│   ├── outputs.tf
│   ├── variables.tf
│   ├── nodepool-api.tf          # API instance pool
│   ├── nodepool-build.tf        # Build instance pool
│   ├── nodepool-client.tf       # Client/orchestrator pool (nested virt!)
│   ├── nodepool-control-server.tf  # Nomad server pool
│   ├── network/
│   │   ├── main.tf              # VCN, subnets, NSGs, NAT, IGW
│   │   ├── ingress.tf           # OCI LB, backend sets, host-based routing, Cloudflare DNS
│   │   ├── outputs.tf
│   │   └── variables.tf
│   └── filestore/
│       └── main.tf              # OCI File Storage (NFS)
├── nomad-cluster-disk-image/
│   ├── main.tf                  # Packer build VCN (isolated)
│   ├── main.pkr.hcl             # Packer OCI builder (Ubuntu 22.04 + Docker + Nomad + Consul)
│   ├── variables.pkr.hcl
│   └── Makefile
├── redis/
│   └── main.tf                  # OCI Redis Cluster (managed)
├── remote-repository/
│   └── main.tf                  # OCIR container registry
└── nomad -> ../provider-gcp/nomad/  # SYMLINK: cloud-agnostic Nomad jobs
```

### 2.2 GCP → OCI Service Mapping (as implemented)

| GCP | OCI (已實作) | Terraform Resource |
|---|---|---|
| Compute Engine MIG | Instance Pool + Instance Configuration | `oci_core_instance_pool`, `oci_core_instance_configuration` |
| MIG Autoscaler | Autoscaling Configuration | `oci_autoscaling_auto_scaling_configuration` |
| GCE Instance Template | Instance Configuration | `oci_core_instance_configuration` |
| GCS Buckets (8 個) | OCI Object Storage | `oci_objectstorage_bucket` |
| Secret Manager | OCI Vault (KMS + Secrets) | `oci_kms_vault`, `oci_vault_secret` |
| Service Account | IAM Dynamic Group + Instance Principal | `oci_identity_dynamic_group`, `oci_identity_policy` |
| Global LB + URL Map | OCI Flexible LB + Routing Policy | `oci_load_balancer_load_balancer`, `oci_load_balancer_load_balancer_routing_policy` |
| Health Check | LB Health Checker | Inline in `oci_load_balancer_backend_set` |
| Firewall Rules | Network Security Groups (NSG) | `oci_core_network_security_group`, `oci_core_network_security_group_security_rule` |
| VPC | VCN | `oci_core_vcn` |
| Cloud NAT | NAT Gateway | `oci_core_nat_gateway` |
| Filestore (NFS) | OCI File Storage | `oci_file_storage_file_system`, `oci_file_storage_mount_target` |
| Artifact Registry | OCIR (Container Registry) | `oci_artifacts_container_repository` |
| Memorystore Redis | OCI Redis Cluster | `oci_redis_redis_cluster` |
| Packer GCE Builder | Packer OCI Builder | `oracle-oci` source |
| Terraform GCS Backend | S3-compatible OCI Object Storage | `backend "s3"` with OCI endpoint |

### 2.3 Key Design Decisions

#### Decision 1: Client Nodes Must Use Intel Shape for Nested KVM

```hcl
# nodepool-client.tf
shape = var.client_machine_type  # MUST be VM.Standard3.Flex (Intel)

platform_config {
  type                             = "INTEL_VM"
  are_virtual_instructions_enabled = true   # VT-x passthrough for Firecracker
  is_symmetric_multi_threading_enabled = true
}
```

- AMD shapes (E4/E5) 的 nested virt 支援在 OCI 上不如 Intel 穩定
- Build nodes **不需要** nested virt，可用 AMD shapes（更便宜）

#### Decision 2: Startup Scripts Reuse GCP Scripts

```hcl
# 所有 nodepool 的 startup script 都引用 GCP 的原始 scripts
templatefile("${path.module}/../../../provider-gcp/nomad-cluster/scripts/start-client.sh", {
  GOOGLE_SERVICE_ACCOUNT_KEY = ""  # OCI uses instance principal
  ...
})
```

- 好處：不用維護兩套 startup scripts
- 風險：scripts 中可能有 GCP-specific 的 `gsutil`/`gcloud` 指令需要替換

#### Decision 3: Nomad Jobs 完全共用

```
nomad -> ../provider-gcp/nomad/   # symlink
```

Nomad job definitions 是雲端無關的 — API、orchestrator、client-proxy 等 jobs 不需要修改。

#### Decision 4: S3-Compatible Backend for Terraform State

```hcl
backend "s3" {
  skip_region_validation      = true
  skip_credentials_validation = true
  skip_metadata_api_check     = true
  force_path_style            = true
  use_path_style              = true
}
```

OCI Object Storage 提供 S3-compatible API，Terraform S3 backend 直接可用。

#### Decision 5: Instance Principal 取代 Service Account Key

```hcl
google_service_account_key = ""  # OCI uses instance principal
```

OCI Dynamic Group + Policy 機制比 GCP service account JSON key 更安全（無需管理 key rotation）。

### 2.4 Root Makefile Changes

```makefile
PROVIDER ?= gcp   # 預設仍為 GCP，設 PROVIDER=oci 切換

# copy-public-builds 新增 OCI 分支
else ifeq ($(PROVIDER),oci)
    oci os object bulk-upload --bucket-name $(PREFIX)fc-kernels ...
    oci os object bulk-upload --bucket-name $(PREFIX)fc-versions ...
```

---

## 3. Transferability Assessment

### 3.1 已完成 (Ready)

| Component | Status | Notes |
|---|---|---|
| Terraform modules (全部) | ✅ 已寫完 | 27 個檔案，所有 node pool + networking + storage |
| IAM / Auth | ✅ | Dynamic group + instance principal |
| Object Storage (8 buckets) | ✅ | 含 lifecycle policies |
| Vault (Secrets) | ✅ | 所有 secrets 已對應 |
| Networking (VCN/NSG/NAT) | ✅ | 含 LB routing |
| Packer image builder | ✅ | OCI builder + isolated VCN |
| Makefile integration | ✅ | `PROVIDER=oci` 切換 |

### 3.2 待驗證 / 已知問題

| Item | Risk | Detail |
|---|---|---|
| **Startup scripts GCP dependency** | **High** | scripts 中可能有 `gsutil cp`, `gcloud` 指令，需要改用 `oci os object get` |
| **LB TLS termination** | **Medium** | `ingress.tf` 中有 `# TODO: Add ssl_configuration for production TLS termination` |
| **LB backend registration** | **Medium** | `nodepool-control-server.tf` 中 `oci_load_balancer_backend` 使用 `load_balancers[count.index].ip_address`，Instance Pool 的 LB integration 可能需要調整 |
| **Consul cluster discovery** | **Medium** | GCP 版使用 `gcloud compute instances list` 做 cluster join，OCI 需改用 `oci compute instance list` 或 tag-based discovery |
| **OCI region 選擇** | **Low** | OCI 沒有台灣 region；最近的是 `ap-tokyo-1` (Tokyo) 或 `ap-osaka-1` (Osaka) |
| **Upstream infra 升級同步** | **Ongoing** | 每週自動 PR 升級 `e2b-dev/infra`，OCI provider 不會自動跟上 |

### 3.3 Migration Effort Estimate

| Phase | 工作 | 時間 |
|---|---|---|
| **P0: Startup script audit** | 檢查所有 `start-*.sh` 中的 GCP CLI 呼叫並替換 | 1-2 days |
| **P1: TLS + LB 完善** | 設定 OCI Certificate Service, LB SSL config | 1-2 days |
| **P2: Packer image build + test** | 在 OCI 建出 image，驗證 Docker/Nomad/Consul 可用 | 2-3 days |
| **P3: Terraform apply + debug** | 首次 `make init && make apply`，解決 OCI API quirks | 3-5 days |
| **P4: E2B functional test** | 建 template, 建 sandbox, 驗證 Firecracker microVM 正常啟動 | 2-3 days |
| **P5: EntryDesk integration** | 修改 EntryDesk SDK domain 指向 OCI, 端到端測試 | 1-2 days |
| **Total** | | **2-3 weeks** |

---

## 4. Cost Comparison

### 4.1 Compute (Current GCP Config → OCI Equivalent)

| Node Pool | GCP Type | GCP $/mo | OCI Shape | OCI OCPU/Mem | OCI $/mo (est.) |
|---|---|---|---|---|---|
| Client x1 | n2-standard-4 | $142 | VM.Standard3.Flex (Intel) | 2 OCPU / 16 GB | ~$80 |
| Client x3 (max) | n2-standard-4 x3 | $427 | VM.Standard3.Flex x3 | 2 OCPU / 16 GB x3 | ~$240 |
| Server x3 | e2-standard-2 x3 | $146 | VM.Standard.E4.Flex x3 | 1 OCPU / 8 GB x3 | ~$75 |
| API x1 | e2-standard-4 | $97 | VM.Standard.E4.Flex | 2 OCPU / 16 GB | ~$50 |
| Build x1 | n2-standard-4 | $142 | VM.Standard.E4.Flex | 2 OCPU / 16 GB | ~$50 |
| **Subtotal (min)** | | **~$527** | | | **~$255** |
| **Subtotal (max, 3 clients)** | | **~$812** | | | **~$415** |

### 4.2 Storage & Network

| Item | GCP $/mo | OCI $/mo | Notes |
|---|---|---|---|
| Boot disks (~850 GB pd-balanced) | ~$85 | ~$22 | OCI Block Volume 顯著便宜 |
| Object Storage (~50 GB) | ~$1 | ~$1.3 | 差不多 |
| Cloud SQL / OCI PG | ~$80-150 | ~$60-100 | OCI PG 便宜 15-20% |
| Data egress (估 500 GB) | ~$60 | **$0** | OCI 前 10 TB 免費 |
| **Subtotal** | **~$226-296** | **~$83-123** |

### 4.3 Total Estimated Savings

| Scenario | GCP $/mo | OCI $/mo | Savings |
|---|---|---|---|
| Min (1 client) | ~$753-823 | ~$338-378 | **~$400-450/mo (55%)** |
| Max (3 clients) | ~$1,038-1,108 | ~$498-538 | **~$540-570/mo (52%)** |
| Annual (avg) | ~$10,800-12,000 | ~$5,000-5,500 | **~$5,500-6,500/yr** |

### 4.4 OCI Pricing Advantages

- **Data egress**: 前 10 TB/mo 免費 (GCP: $0.12/GB)
- **Block Storage**: ~$0.025/GB vs GCP $0.10/GB (pd-balanced)
- **Flex shapes**: 精確配置 OCPU + Memory，不浪費
- **Always Free**: 開發/測試可用免費 VM (1/8 OCPU, 1 GB)

### 4.5 OCI Pricing Risks

- **Region latency**: Tokyo/Osaka 到台灣 ~25-50ms RTT（GCP asia-east1 是 <5ms）
- **Bare metal premium**: 若未來需要 bare metal (高密度 Firecracker)，成本計算會不同
- **CUD 差異**: GCP 1yr CUD 37% off vs OCI UCM 需議價

---

## 5. Module Deep Dive

### 5.1 init/ — Foundation

建立所有基礎資源：
- **OCI Vault** (DEFAULT type) + AES-256 master key
- **IAM Dynamic Group**: match rule `ALL {instance.compartment.id = '<compartment>'}`
- **IAM Policy**: 9 statements covering objects, buckets, secrets, repos, compute, networking
- **Secrets** (10 個): cloudflare-api-token, consul-secret-id, nomad-secret-id, grafana-api-key, launch-darkly, analytics-collector-host/token, routing-domains, notification-email, redis-tls-ca
- **OCIR Repos**: `e2b-orchestration`, `e2b-custom-environments`
- **Object Storage Buckets** (8 個):
  - `loki-storage` (8-day lifecycle delete)
  - `envs-docker-context`
  - `instance-setup`
  - `fc-kernels`, `fc-versions`, `fc-env-pipeline`
  - `clickhouse-backups` (30-day lifecycle delete)
  - `fc-templates` (auto-tiering to InfrequentAccess)
  - `fc-build-cache` (auto-tiering)

### 5.2 nomad-cluster/network/ — VCN + Load Balancer

**VCN**: `10.0.0.0/16` with:
- Public subnet `10.0.0.0/24` (IGW route, instances get public IP)
- Private subnet `10.0.1.0/24` (NAT route, no public IP)

**NSGs**:
- `cluster-nsg`: internal all-traffic, egress all, SSH (dev: 0.0.0.0/0, prod: VCN only), health checks from VCN
- `lb-nsg`: HTTPS 443 ingress, egress to cluster NSG

**OCI Flexible Load Balancer** (10-100 Mbps):
- 4 backend sets: api, session, docker-reverse-proxy, nomad
- Host-based routing:
  - `api.<domain>` → api backend
  - `docker.<domain>` → docker-reverse-proxy backend
  - `nomad.<domain>` → nomad backend
  - `*.<domain>` → session (client-proxy) backend

**Cloudflare DNS**: Wildcard A record pointing to OCI LB IP

### 5.3 nodepool-client.tf — Firecracker Host (Critical)

最重要的 node pool — 跑 Firecracker microVM 的機器。

```hcl
platform_config {
  type                             = "INTEL_VM"
  are_virtual_instructions_enabled = true   # /dev/kvm passthrough
}
```

- Shape: `VM.Standard3.Flex` (Intel only, for nested virt)
- Boot disk: 300 GB
- Autoscaling: CPU threshold based (scale-out > target, scale-in < target - 20%)
- Cool down: 240 seconds
- Reuse GCP `start-client.sh` with OCI instance principal

### 5.4 Packer Image (nomad-cluster-disk-image/)

Base: Ubuntu 22.04 on OCI, built with `oracle-oci` Packer plugin.

Provisioners:
1. Copy setup files from `provider-gcp/` (reuse!)
2. Install Docker + daemon.json
3. Install OCI CLI (`pip3 install oci-cli`) — 取代 gcloud/gcsfuse
4. Install system tools (jq, qemu-utils, nfs-common, etc.)
5. Install Go (snap)
6. Install Consul 1.16.2, Nomad 1.6.2, Vault 1.20.3
7. Configure `nf_conntrack_max = 2097152`

### 5.5 Redis (redis/)

```hcl
resource "oci_redis_redis_cluster" "main" {
  node_count         = 3        # default
  node_memory_in_gbs = 4        # default
  software_version   = "REDIS_7_0"
  subnet_id          = private_subnet
}
```

Note: 目前 GCP 版 `REDIS_MANAGED=false`（自己跑在 Nomad 上），OCI 版提供 managed 選項但預設也是 false。

---

## 6. Outstanding TODOs — Deep Analysis

### TODO 1: LB TLS Termination [Low effort]

**Problem**: OCI LB listener 設定為 HTTP on 443，沒有 TLS termination。

**Solution**: 用 **Cloudflare Origin CA**（推薦）

- Cloudflare 已是 CDN/proxy，瀏覽器不直接連 OCI — Origin CA 夠用
- 15 年效期，免 renewal automation
- 完全免費

**Implementation** (4 Terraform resources):

```hcl
# 1. 產生 RSA key
resource "tls_private_key" "origin" {
  algorithm = "RSA"
  rsa_bits  = 2048
}

# 2. 產生 CSR
resource "tls_cert_request" "origin" {
  private_key_pem = tls_private_key.origin.private_key_pem
  subject { common_name = "sandbox.entrydesk.com" }
}

# 3. Cloudflare 簽發 Origin CA cert
resource "cloudflare_origin_ca_certificate" "lb" {
  csr                = tls_cert_request.origin.cert_request_pem
  hostnames          = ["sandbox.entrydesk.com", "*.sandbox.entrydesk.com"]
  request_type       = "origin-rsa"
  requested_validity = 5475  # 15 years
}

# 4. 上傳到 OCI LB
resource "oci_load_balancer_certificate" "origin_ca" {
  certificate_name   = "sandbox-entrydesk-origin-ca"
  load_balancer_id   = oci_load_balancer_load_balancer.main.id
  public_certificate = cloudflare_origin_ca_certificate.lb.certificate
  private_key        = tls_private_key.origin.private_key_pem
  lifecycle { create_before_destroy = true }
}
```

Listener 加上 `ssl_configuration`:

```hcl
ssl_configuration {
  certificate_name        = oci_load_balancer_certificate.origin_ca.certificate_name
  verify_peer_certificate = false
  protocols               = ["TLSv1.2", "TLSv1.3"]
  cipher_suite_name       = "oci-default-ssl-cipher-suite-v1"
}
```

Also: Cloudflare zone SSL mode 設為 **Full (strict)**。

---

### TODO 2: Startup Scripts GCP CLI Audit [BLOCKER — High effort]

**Problem**: 6 個 scripts 共 **~30 個 GCP-specific 呼叫**，且有 **3 個 Terraform template variable mismatch**（`terraform plan` 會直接失敗）。

**Affected Scripts** (all in `iac/provider-gcp/nomad-cluster/scripts/`):

| Script | Used By | GCP Calls |
|---|---|---|
| `start-client.sh` | Client + Build pools | gsutil x2, gcsfuse x3, GCE metadata, GCE disk paths, Docker auth |
| `start-api.sh` | API pool | gsutil x2, Docker auth |
| `start-server.sh` | Server pool | gsutil x2 |
| `start-clickhouse.sh` | ClickHouse pool | gsutil x2, GCE metadata, GCE disk paths, Docker auth |
| `run-consul.sh` | All (sourced) | GCE metadata x6, Consul `provider=gce` auto-join |
| `run-nomad.sh` | All (sourced) | GCE metadata x5 |

**GCP → OCI Replacement Map**:

| GCP Code | OCI Equivalent |
|---|---|
| `gsutil cp gs://bucket/file /path` | `oci os object get --bucket-name bucket --name file --file /path` |
| `gcsfuse bucket /mount` | `rclone mount` or `s3fs-fuse` (OCI S3-compat API) or pre-sync with `oci os object bulk-download` |
| `curl metadata.google.internal/computeMetadata/v1/instance/name -H "Metadata-Flavor: Google"` | `curl 169.254.169.254/opc/v2/instance/ -H "Authorization: Bearer Oracle" \| jq -r '.displayName'` |
| `curl .../network-interfaces/0/ip` | `curl .../opc/v2/vnics/ \| jq -r '.[0].privateIp'` |
| `curl .../instance/zone` (parse region) | `curl .../opc/v2/instance/ \| jq -r '.regionInfo.regionIdentifier'` |
| `curl .../project/project-id` | `curl .../opc/v2/instance/ \| jq -r '.compartmentId'` |
| `curl .../instance/attributes/$key` | `curl .../opc/v2/instance/ \| jq -r '.metadata.<key>'` |
| `/dev/disk/by-id/google-local-nvme-ssd-$i` | `/dev/oracleoci/oraclevd*` or `/dev/sdb`, `/dev/sdc` |
| `${GCP_REGION}-docker.pkg.dev` + `_json_key_base64` | `${OCI_REGION}.ocir.io` + auth token / instance principal |
| Consul `provider=gce project_name=... tag_value=...` | Consul `provider=oci region=... compartment_id=... tag_key=... tag_value=...` |

**Terraform Template Variable Mismatches** (immediate blockers):

| Script Expects | OCI TF Passes | Fix |
|---|---|---|
| `LOCAL_SSD` | (not passed) | Add to OCI TF or rename in script |
| `CACHE_DISK_COUNT` | `LOCAL_CACHE_DISK_COUNT` | Name mismatch |
| `SET_ORCHESTRATOR_VERSION_METADATA` | (not passed) | Add to OCI TF |

**Recommendation**: Cloud-agnostic 不可行。建立 `iac/provider-oci/nomad-cluster/scripts/` 放 OCI 專屬版本，共用邏輯（hugepages, swap, sysctl）抽到 `common.sh`。

---

### TODO 3: LB Backend Registration [Critical — 3 bugs]

**Problem**: `nodepool-control-server.tf` 的 backend registration 寫法有 3 個 bug：

1. **`load_balancers[count.index].ip_address` 屬性不存在** — plan 直接失敗
2. **`load_balancers` 是 TypeSet 不可 index** — `[0]` 語法無效
3. **API pool 和 Client pool 完全沒有 LB 註冊** — runtime 會 503

**Fix**: 用 `load_balancers {}` block 在 `oci_core_instance_pool` 內定義（OCI 自動管理 backend 註冊/註銷）：

```hcl
# Server pool — 修正
resource "oci_core_instance_pool" "server" {
  # ... existing config ...
  load_balancers {
    backend_set_name = module.network.nomad_backend_set_name
    load_balancer_id = module.network.lb_id
    port             = var.nomad_port
    vnic_selection   = "PrimaryVnic"
  }
  lifecycle { ignore_changes = [load_balancers, freeform_tags] }
}
# DELETE the separate oci_load_balancer_backend "server" resource

# API pool — 新增
resource "oci_core_instance_pool" "api" {
  # ... existing config ...
  load_balancers {
    backend_set_name = module.network.api_backend_set_name
    load_balancer_id = module.network.lb_id
    port             = var.api_port.port
    vnic_selection   = "PrimaryVnic"
  }
}

# Client pool — 新增 2 個 backend set
resource "oci_core_instance_pool" "client" {
  # ... existing config ...
  load_balancers {
    backend_set_name = module.network.docker_reverse_proxy_backend_set_name
    load_balancer_id = module.network.lb_id
    port             = var.docker_reverse_proxy_port.port
    vnic_selection   = "PrimaryVnic"
  }
  load_balancers {
    backend_set_name = module.network.session_backend_set_name
    load_balancer_id = module.network.lb_id
    port             = var.edge_proxy_port.port
    vnic_selection   = "PrimaryVnic"
  }
}
```

Build pool 不需要 LB（internal only）。

---

### TODO 4: Cache Block Volumes [Medium effort]

**Problem**: Client 和 Build nodes 缺少 cache disk attachment，startup scripts 預期有 disk 可以 RAID。

**Solution**: 用 `dynamic "block_volumes"` 在 `oci_core_instance_configuration` 內定義：

```hcl
resource "oci_core_instance_configuration" "client" {
  instance_details {
    instance_type = "compute"
    launch_details { ... }

    dynamic "block_volumes" {
      for_each = range(var.client_cluster_cache_disk_count)
      content {
        create_details {
          compartment_id = var.oci_compartment_id
          display_name   = "${local.client_pool_name}-cache-${block_volumes.value}"
          size_in_gbs    = var.client_cluster_cache_disk_size_gb
          vpus_per_gb    = var.client_cluster_cache_disk_type  # default 20
        }
        attach_details {
          type         = "paravirtualized"
          display_name = "${local.client_pool_name}-cache-${block_volumes.value}"
          is_read_only = false
          is_shareable = false
        }
      }
    }
  }
}
```

**OCI Block Volume Performance Tiers**:

| VPU | Name | IOPS/GB | Max IOPS | 對應 GCP |
|-----|------|---------|----------|----------|
| 0 | Lower Cost | 2 | 3,000 | — |
| 10 | Balanced | 60 | 25,000 | ≈ pd-balanced (但 IOPS/GB 高 10x) |
| **20** | **Higher Performance** | **75** | **50,000** | **推薦用於 Firecracker cache** |
| 30+ | Ultra High | 90+ | 75,000+ | 需特定 shape |

- `paravirtualized` attachment → disks 出現在 `/dev/oracleoci/oraclevdb`, `/dev/sdb` 等
- 每個 instance 啟動時自動建 volume，終止時自動刪除（匹配 GCP local SSD 的暫態性）
- DenseIO shapes（local NVMe, 230K+ IOPS）不推薦 — 最小 6.8 TB 太浪費

---

### TODO 5: Monitoring Agent [Low effort]

**Problem**: GCP Cloud Ops Agent 收集 host metrics + Nomad/Consul logs，OCI 上不可用。

**Solution**: **不需要新 agent** — 擴展現有 OTEL Collector + Vector

**現有 E2B 監控架構**:

| Layer | Tool | 收集內容 | Backend |
|---|---|---|---|
| Host-level | GCP Ops Agent ❌ | Host metrics, Nomad/Consul logs | GCP Cloud Logging |
| App logs | Vector (Nomad job) | Nomad alloc logs | Grafana Loki |
| Traces/metrics | OTEL Collector (Nomad job) | App traces, metrics | Grafana Cloud OTLP + ClickHouse |

**Migration plan**:

1. **Host metrics**: 在 OTEL Collector config 加 `hostmetricsreceiver`

```yaml
receivers:
  hostmetrics:
    root_path: /hostfs/root    # 因為跑在容器中
    collection_interval: 120s
    scrapers:
      cpu:
      memory:
      disk:
      network:
```

Nomad job HCL 加 volume mount:

```hcl
config {
  volumes = [
    "/proc:/hostfs/proc:ro",
    "/sys:/hostfs/sys:ro",
    "/:/hostfs/root:ro",
  ]
}
```

2. **Nomad daemon logs**: 在 Vector config 加 `file` source

```toml
[sources.nomad_daemon_logs]
type = "file"
include = ["/opt/nomad/log/*.log"]
```

3. **Consul journal logs**: 在 Vector config 加 `journald` source

```toml
[sources.consul_journal]
type = "journald"
units = ["consul"]
```

4. **Packer image**: OCI 版不安裝 Ops Agent，不 copy `gc-ops.config.yaml`

**OCI Management Agent 不推薦** — 送資料到 OCI Monitoring（不是 Grafana Cloud），且不收集 Nomad/Consul logs。

---

## 7. Revised Assessment

### Severity Summary

| TODO | Severity | Effort | Blocks terraform plan? | Blocks runtime? |
|---|---|---|---|---|
| 1. TLS termination | Low | 1 day | No | No (Cloudflare handles) |
| **2. Startup scripts** | **BLOCKER** | **5-8 days** | **Yes (3 var mismatches)** | **Yes (all scripts fail)** |
| **3. LB backend registration** | **Critical** | 1 day | **Yes (attr not exist)** | **Yes (503 errors)** |
| 4. Cache block volumes | Medium | 1-2 days | No | Partial (no cache) |
| 5. Monitoring agent | Low | 1-2 days | No | No (runs without) |

### True Migration Effort (Revised)

原估計 2-3 weeks 太樂觀。考慮 startup scripts 需要完整重寫：

| Phase | Work | Time |
|---|---|---|
| **P0: Fix terraform blockers** | TF var mismatches (TODO 2 partial), LB backend registration (TODO 3) | 1-2 days |
| **P1: Startup scripts rewrite** | 6 scripts OCI 版本，metadata/storage/auth/disk/Consul auto-join | **5-8 days** |
| **P2: TLS + Block volumes** | TODO 1 + TODO 4 | 2-3 days |
| **P3: Packer image + first apply** | Build OCI image, debug TF apply | 3-5 days |
| **P4: Functional testing** | Template build, sandbox boot, Firecracker microVM | 2-3 days |
| **P5: EntryDesk integration** | SDK domain switch, E2E test | 1-2 days |
| **P6: Monitoring** | OTEL + Vector config (TODO 5) | 1-2 days |
| **Total** | | **3-4 weeks** |

### Should We Migrate?

| Factor | Score | Notes |
|---|---|---|
| Cost savings | Mid | ~$5,500-6,500/yr，規模小 |
| Implementation maturity | Low | Terraform 框架在但 startup scripts 完全不能跑 |
| Operational risk | High | 無 upstream 支援、無台灣 region、需維護 2 套 scripts |
| Engineering effort | High | 3-4 weeks (revised from 2-3) |
| ROI | **Questionable** | 3-4 weeks 工程時間 vs $6K/yr savings，breakeven ~1 year |

### Decision Matrix

- **If E2B usage will grow 3x+** → 值得，savings 放大到 $15K+/yr
- **If current scale stays the same** → **不建議**，ROI 太低
- **If latency to Taiwan matters** → 不建議，OCI 最近 region 在 Tokyo/Osaka (~25-50ms vs <5ms)
- **If Oracle 提供 free credits / 談成 UCM 折扣** → 重新評估

### Next Steps (if proceeding)

1. Fix 3 Terraform template variable mismatches (immediate, makes `terraform plan` not crash)
2. Fix LB backend registration (immediate, 3 critical bugs)
3. Write OCI startup scripts (`iac/provider-oci/nomad-cluster/scripts/`)
4. Add Cloudflare Origin CA TLS termination
5. Add `dynamic "block_volumes"` to client + build instance configs
6. Test Packer image build on OCI
7. First `terraform apply` in dev environment
8. Firecracker microVM boot test
9. Extend OTEL Collector + Vector for monitoring
10. EntryDesk end-to-end integration test
