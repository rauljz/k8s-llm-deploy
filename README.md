# k8s-llm-deploy

Production-oriented Kubernetes infrastructure for serving Large Language Models with [vLLM](https://github.com/vllm-project/vllm). Includes a Helm chart, Kustomize overlays, and ArgoCD Application manifests — deployable via GitOps or imperative workflows.

```
┌─────────────────────────────────────────────────────────────────┐
│                         Git Repository                          │
│  helm/llm-inference/  │  manifests/overlays/{dev,prod}/        │
└──────────────┬────────────────────────┬─────────────────────────┘
               │                        │
       ┌───────▼───────┐        ┌───────▼───────┐
       │    ArgoCD     │        │  helm upgrade │
       │  Application  │        │   / kubectl   │
       └───────┬───────┘        └───────┬───────┘
               │                        │
               └────────────┬───────────┘
                            ▼
              ┌─────────────────────────┐
              │   Namespace: llm-*      │
              │  ┌───────────────────┐  │
              │  │  Deployment (vLLM)│  │
              │  │  + PVC (HF cache) │  │
              │  │  + ConfigMap      │  │
              │  │  + Secret (HF tok)│  │
              │  └─────────┬─────────┘  │
              │            │            │
              │  ┌─────────▼─────────┐  │
              │  │  Service :8000    │  │
              │  │  HPA (1→N pods)   │  │
              │  │  PDB              │  │
              │  └───────────────────┘  │
              └─────────────────────────┘
                            │
                            ▼
                   OpenAI-compatible API
                   POST /v1/chat/completions
```

## What this repo demonstrates

| Capability | Implementation |
|---|---|
| LLM serving | vLLM OpenAI-compatible API (`vllm/vllm-openai`) |
| Packaging | Helm chart with dev/prod value overlays |
| GitOps | Kustomize base + overlays, ArgoCD Applications |
| Autoscaling | HPA v2 with CPU/memory targets and scale behavior |
| Config | ConfigMap for model/runtime params |
| Secrets | Secret for HuggingFace token (gated models) |
| Resilience | Liveness/readiness probes, PodDisruptionBudget |
| Storage | PVC for HuggingFace model cache |
| Security | `runAsNonRoot`, dropped capabilities, optional NetworkPolicy |
| Prod extras | Ingress + TLS, GPU node scheduling, multi-replica HPA |

Default model: **TinyLlama-1.1B-Chat** (small, no gated access — ideal for demos and CPU/GPU dev clusters).

---

## Prerequisites

| Tool | Version | Purpose |
|---|---|---|
| Kubernetes | ≥ 1.25 | Runtime |
| kubectl | ≥ 1.25 | Cluster interaction |
| Helm | ≥ 3.12 | Chart deployment |
| (optional) ArgoCD | ≥ 2.8 | GitOps sync |
| (optional) NVIDIA GPU Operator | — | GPU nodes for prod |

For local testing: [kind](https://kind.sigs.k8s.io/), [minikube](https://minikube.sigs.k8s.io/), or any cloud cluster with enough memory (≥ 8 Gi per pod for TinyLlama).

---

## Quick start (Helm)

```bash
# Clone and enter the repo
git clone https://github.com/rauljz/k8s-llm-deploy.git
cd k8s-llm-deploy

# Lint and render templates
make lint
make template

# Deploy to dev (single replica, reduced resources)
make deploy-dev

# Wait for the pod to pull the model and become Ready (~2-5 min first run)
kubectl get pods -n llm-inference -w

# Port-forward and test
make port-forward   # localhost:8000
make test           # runs scripts/smoke-test.sh
```

### Manual Helm install

```bash
helm upgrade --install llm-inference ./helm/llm-inference \
  -n llm-inference --create-namespace \
  -f helm/llm-inference/values-dev.yaml
```

---

## Quick start (Kustomize)

```bash
# Preview rendered manifests
make kustomize-dev

# Apply dev overlay (namespace: llm-inference-dev)
make apply-dev

kubectl get all -n llm-inference-dev
kubectl port-forward -n llm-inference-dev svc/llm-inference 8000:8000
```

---

## GitOps with ArgoCD

This repo follows a **declarative, environment-per-overlay** pattern:

```
manifests/
├── base/                  # Shared resources (DRY)
│   ├── deployment.yaml
│   ├── service.yaml
│   ├── hpa.yaml
│   ├── configmap.yaml
│   ├── secret.yaml        # placeholder — use SealedSecrets in prod
│   └── kustomization.yaml
└── overlays/
    ├── dev/               # namespace: llm-inference-dev
    └── prod/              # namespace: llm-inference + Ingress + GPU
```

### Bootstrap ArgoCD Applications

1. Update `repoURL` in `argocd/*.yaml` with your GitHub username.
2. Apply the Application manifest:

```bash
# Dev — auto-sync enabled
kubectl apply -f argocd/application-dev.yaml

# Prod — manual sync (safer for production)
kubectl apply -f argocd/application-prod.yaml

# Alternative: deploy via Helm through ArgoCD
kubectl apply -f argocd/application-helm.yaml
```

3. Verify sync status:

```bash
argocd app get llm-inference-dev
argocd app sync llm-inference-prod   # manual for prod
```

### Environment promotion flow

```
feature branch → PR → merge to main
                          │
              ┌───────────┴───────────┐
              ▼                       ▼
     overlays/dev (auto-sync)   overlays/prod (manual sync)
     llm-inference-dev          llm-inference
```

---

## API usage

Once the service is reachable (port-forward or Ingress):

```bash
# Health
curl http://localhost:8000/health

# List models
curl http://localhost:8000/v1/models

# Chat completion (OpenAI-compatible)
curl http://localhost:8000/v1/chat/completions \
  -H "Content-Type: application/json" \
  -d '{
    "model": "TinyLlama/TinyLlama-1.1B-Chat-v1.0",
    "messages": [{"role": "user", "content": "Explain Kubernetes in one sentence."}],
    "max_tokens": 128
  }'
```

Works with any OpenAI SDK — just point `base_url` to your service:

```python
from openai import OpenAI

client = OpenAI(base_url="http://localhost:8000/v1", api_key="unused")
response = client.chat.completions.create(
    model="TinyLlama/TinyLlama-1.1B-Chat-v1.0",
    messages=[{"role": "user", "content": "Hello!"}],
)
print(response.choices[0].message.content)
```

---

## Configuration

### Switch models

**Helm** — edit `values.yaml` or override at install time:

```bash
helm upgrade llm-inference ./helm/llm-inference \
  --set model.id="mistralai/Mistral-7B-Instruct-v0.2" \
  --set model.maxModelLen=4096
```

**Kustomize** — patch `manifests/overlays/<env>/patches/configmap.yaml`.

### Gated models (Llama, etc.)

```bash
# Create secret out-of-band (never commit real tokens)
kubectl create secret generic llm-inference-hf-token \
  -n llm-inference \
  --from-literal=huggingface-token="$HF_TOKEN"

# Helm prod deploy references existing secret
helm upgrade --install llm-inference ./helm/llm-inference \
  -f helm/llm-inference/values-prod.yaml \
  --set secrets.existingSecret=llm-inference-hf-token
```

For GitOps, use [Sealed Secrets](https://github.com/bitnami-labs/sealed-secrets) or [External Secrets Operator](https://external-secrets.io/).

### Enable GPU (production)

```yaml
# helm/llm-inference/values-prod.yaml (already configured)
gpu:
  enabled: true
resources:
  requests:
    nvidia.com/gpu: "1"
  limits:
    nvidia.com/gpu: "1"
```

Requires NVIDIA device plugin or GPU Operator on the cluster.

### Autoscaling

HPA scales on CPU (and optionally memory in prod). For request-rate scaling, integrate [Prometheus Adapter](https://github.com/kubernetes-sigs/prometheus-adapter) with a custom metric like `vllm:num_requests_waiting`.

---

## Repository structure

```
.
├── argocd/                     # ArgoCD Application CRs
├── helm/llm-inference/         # Helm chart
│   ├── Chart.yaml
│   ├── values.yaml             # Defaults
│   ├── values-dev.yaml         # Dev overlay
│   ├── values-prod.yaml        # Prod overlay
│   └── templates/
│       ├── deployment.yaml
│       ├── service.yaml
│       ├── hpa.yaml
│       ├── configmap.yaml
│       ├── secret.yaml
│       ├── pdb.yaml
│       ├── pvc.yaml
│       ├── ingress.yaml
│       └── networkpolicy.yaml
├── manifests/
│   ├── base/
│   └── overlays/{dev,prod}/
├── scripts/
│   └── smoke-test.sh
├── Makefile
└── README.md
```

---

## Makefile reference

```bash
make help            # List all targets
make lint            # Helm lint (all value files)
make template        # Render Helm templates (dev)
make deploy-dev      # Helm install dev
make deploy-prod     # Helm install prod
make kustomize-dev   # Build Kustomize dev overlay
make apply-dev       # kubectl apply dev overlay
make port-forward    # Forward :8000 to service
make test            # Smoke test API
make argocd-dev      # Register ArgoCD app (dev)
```

---

## Production checklist

- [ ] Replace `rauljz` in ArgoCD manifests
- [ ] Configure real HuggingFace token via External Secrets / Sealed Secrets
- [ ] Set `ingress.hosts` and TLS issuer for your domain
- [ ] Tune `resources` and `gpu` for your model size
- [ ] Enable `networkPolicy` in prod (`values-prod.yaml`)
- [ ] Set up monitoring: scrape `/metrics` (Prometheus annotations included)
- [ ] Configure backup for PVC if model cache is large
- [ ] Review HPA limits vs. GPU quota

---

## Why vLLM?

[vLLM](https://github.com/vllm-project/vllm) is the de facto standard for high-throughput LLM inference in production K8s environments (used by many ML platform teams). It provides:

- PagedAttention for efficient KV-cache memory
- Continuous batching
- OpenAI-compatible REST API
- Tensor parallelism for multi-GPU

---

## License

MIT
