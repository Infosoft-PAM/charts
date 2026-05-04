<div align="center">

# 🗂️ Infosoft-PAM · Central Helm Charts Repository

**Umbrella Chart Orchestration Hub for the PAM Platform**

[![License](https://img.shields.io/badge/License-Apache_2.0-blue.svg)](LICENSE)
[![Helm](https://img.shields.io/badge/Helm-v3.14+-0F1689?logo=helm)](https://helm.sh)
[![OCI](https://img.shields.io/badge/OCI-GHCR-24292e?logo=github)](https://github.com/orgs/Infosoft-PAM/packages)
[![Lint & Test](https://github.com/Infosoft-PAM/charts/actions/workflows/lint-and-test.yml/badge.svg)](https://github.com/Infosoft-PAM/charts/actions/workflows/lint-and-test.yml)
[![Publish OCI](https://github.com/Infosoft-PAM/charts/actions/workflows/publish-oci.yml/badge.svg)](https://github.com/Infosoft-PAM/charts/actions/workflows/publish-oci.yml)

*One chart to rule them all.*

</div>

---

## 🏛️ What Is This?

This repository is the **central orchestration hub** for the Infosoft-PAM platform. It contains a single **Umbrella (Mother) Chart** — `pam-stack` — that composes three independently-versioned sub-charts into a single, atomic Helm release.

You deploy the entire platform with one command. You tune each service from one file.

```
charts/  ← this repo
└── deployments/
    └── pam-stack/            ← Umbrella Chart
        ├── Chart.yaml        ← declares sub-chart dependencies
        ├── values.yaml       ← centralized config for all services
        ├── values.staging.yaml
        ├── values.production.yaml
        └── templates/        ← intentionally empty (sub-charts own resources)
```

---

## 🗺️ Service Map

```
                         Internet
                             │
                    ┌────────▼──────────┐
                    │    edge-proxy      │  pam-edge-proxy sub-chart
                    │  (Envoy Gateway)  │
                    │                   │
                    │  :80  → 301 HTTPS │
                    │  :443 TLS term.   │
                    │  CORS + XFF       │
                    │  Rate Limit       │
                    └──────┬──────┬─────┘
                           │      │
          /api/* , /docs   │      │   / (catch-all)
                    ┌──────▼──┐ ┌─▼──────────┐
                    │  core   │ │    ui       │
                    │ FastAPI │ │ React/Nginx │
                    │  :8000  │ │    :80      │
                    │pam-core │ │  pam-ui     │
                    │sub-chart│ │  sub-chart  │
                    └─────────┘ └────────────┘
```

### Sub-chart Dependency Map

| Alias | Sub-chart | Source Repository | Role |
|---|---|---|---|
| `edgeProxy` | `pam-edge-proxy` | [edge-proxy](https://github.com/Infosoft-PAM/edge-proxy) | TLS, redirect, CORS, rate limiting |
| `core` | `pam-core` | [core](https://github.com/Infosoft-PAM/core) | FastAPI REST API & business logic |
| `ui` | `pam-ui` | [ui](https://github.com/Infosoft-PAM/ui) | React frontend served by Nginx |

---

## 🚀 Quick Start

### Prerequisites

| Tool | Version | Install |
|---|---|---|
| kubectl | ≥ 1.28 | [docs](https://kubernetes.io/docs/tasks/tools/) |
| helm | ≥ 3.14 | `brew install helm` |
| A Kubernetes cluster | ≥ 1.28 | EKS / GKE / k3s / kind |

### 1 — Bootstrap the cluster (one-time)

This installs Gateway API CRDs, the Envoy Gateway controller, and fetches sub-chart archives:

```bash
git clone https://github.com/Infosoft-PAM/charts.git
cd charts
./scripts/init-stack.sh
```

### 2 — Deploy to staging

```bash
./scripts/deploy.sh staging
```

### 3 — Deploy to production

```bash
./scripts/deploy.sh production
```

The production deploy has a **5-second safety pause** — press `Ctrl+C` to abort.

### 4 — Verify

```bash
GW_IP=$(kubectl get gateway pam-gateway -n pam \
  -o jsonpath='{.status.addresses[0].value}')

curl -k https://$GW_IP/healthz    # → {"status":"ok"}
curl -k https://$GW_IP/api/v1/   # → FastAPI
curl -k https://$GW_IP/          # → React UI
```

---

## ⚙️ Configuration

All configuration lives in [`deployments/pam-stack/values.yaml`](deployments/pam-stack/values.yaml).

### Global Block

Values in the `global:` block are automatically passed to **every sub-chart**:

```yaml
global:
  domain: "pam.local"              # Platform domain
  imageRegistry: "docker.io/amitbbd"  # Default image registry
  clusterIssuer: "letsencrypt-prod"   # cert-manager ClusterIssuer
  namespace: pam
```

### Per-Service Overrides

Each sub-chart is tuned under its alias key:

```yaml
core:
  replicaCount: 3
  resources:
    limits:
      cpu: 1000m
      memory: 1Gi

ui:
  replicaCount: 2

edgeProxy:
  envoyProxy:
    serviceType: LoadBalancer   # or NodePort for local testing
    replicas: 2
```

### Environment Overlays

| File | Purpose |
|---|---|
| `values.yaml` | Base defaults (used in every deployment) |
| `values.staging.yaml` | Overrides for staging (single replicas, staging TLS issuer, debug logging) |
| `values.production.yaml` | Overrides for production (HA replicas, autoscaling, production TLS issuer) |

Apply overlays with `-f`:
```bash
helm upgrade --install pam-stack deployments/pam-stack/ \
  -f deployments/pam-stack/values.yaml \
  -f deployments/pam-stack/values.production.yaml \
  --namespace pam
```

---

## ➕ How to Add a New Microservice

Adding a new service (e.g., `pam-notifications`) is a four-step process:

### Step 1 — Add the dependency to `Chart.yaml`

```yaml
# deployments/pam-stack/Chart.yaml
dependencies:
  # ... existing entries ...
  - name: pam-notifications
    version: "1.0.0"
    repository: "https://github.com/Infosoft-PAM/notifications"
    alias: notifications
    condition: notifications.enabled
```

### Step 2 — Add override values to `values.yaml`

```yaml
# deployments/pam-stack/values.yaml
notifications:
  enabled: true
  replicaCount: 2
  service:
    port: 8080
  resources:
    limits:
      cpu: 500m
      memory: 512Mi
```

### Step 3 — Add a routing rule to the edge-proxy chart

In [`edge-proxy/charts/templates/routes.yaml`](https://github.com/Infosoft-PAM/edge-proxy), add a new path match:

```yaml
- matches:
    - path:
        type: PathPrefix
        value: /notifications/
  backendRefs:
    - name: pam-notifications-service
      port: 8080
```

### Step 4 — Update and re-deploy

```bash
helm dependency update deployments/pam-stack/
./scripts/deploy.sh staging
```

---

## 🔄 CI/CD Pipelines

| Workflow | Trigger | What it does |
|---|---|---|
| [`lint-and-test.yml`](.github/workflows/lint-and-test.yml) | PR opened/updated | `helm lint --strict` on all 3 overlay combos + Trivy scan |
| [`publish-oci.yml`](.github/workflows/publish-oci.yml) | Push to `main` / `v*` tags | Packages and pushes chart to GHCR OCI |

### Install from GHCR

Once published, the chart can be installed directly from the registry:

```bash
helm install pam-stack \
  oci://ghcr.io/infosoft-pam/charts/pam-stack \
  --version 1.0.0 \
  --namespace pam \
  --create-namespace
```

### Required GitHub Secrets

| Secret | Description |
|---|---|
| `GITHUB_TOKEN` | Auto-provided by Actions — used for GHCR push (`packages: write` permission) |

No additional secrets needed — GHCR uses the built-in `GITHUB_TOKEN`.

---

## 🆙 Day-2 Operations

### Upgrade a single sub-chart version

```bash
# Edit Chart.yaml to bump the version, then:
helm dependency update deployments/pam-stack/
./scripts/deploy.sh production
```

### Scale a service without redeploying

```bash
kubectl scale deployment pam-core --replicas=5 -n pam
```

### Rollback

```bash
helm history pam-stack -n pam
helm rollback pam-stack <REVISION> -n pam --wait
```

### Uninstall

```bash
helm uninstall pam-stack --namespace pam
kubectl delete namespace pam   # ⚠️ deletes all resources in the namespace
```

---

## 📚 Resources

- [Helm Umbrella Charts](https://helm.sh/docs/howto/charts_tips_and_tricks/#complex-charts-with-many-dependencies)
- [Envoy Gateway Docs](https://gateway.envoyproxy.io/docs/)
- [Kubernetes Gateway API](https://gateway-api.sigs.k8s.io/)
- [cert-manager](https://cert-manager.io/docs/)
- [GHCR OCI Helm Registry](https://docs.github.com/en/packages/working-with-a-github-packages-registry/working-with-the-container-registry)

---

## 📜 License

Copyright © 2024 Infosoft-PAM Contributors.  
Released under the [Apache License 2.0](LICENSE).
