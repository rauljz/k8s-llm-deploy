.PHONY: help lint template deploy-dev deploy-prod diff-dev diff-prod port-forward test smoke

CHART := helm/llm-inference
RELEASE ?= llm-inference
NAMESPACE ?= llm-inference

help: ## Show this help
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-18s\033[0m %s\n", $$1, $$2}'

lint: ## Lint Helm chart
	helm lint $(CHART)
	helm lint $(CHART) -f $(CHART)/values-dev.yaml
	helm lint $(CHART) -f $(CHART)/values-prod.yaml

template: ## Render Helm templates (dev)
	helm template $(RELEASE) $(CHART) -f $(CHART)/values-dev.yaml

template-prod: ## Render Helm templates (prod)
	helm template $(RELEASE) $(CHART) -f $(CHART)/values-prod.yaml \
		--set secrets.existingSecret=llm-inference-hf-token

kustomize-dev: ## Build Kustomize overlay (dev)
	kubectl kustomize manifests/overlays/dev

kustomize-prod: ## Build Kustomize overlay (prod)
	kubectl kustomize manifests/overlays/prod

diff-dev: ## Diff dev overlay against cluster
	kubectl diff -k manifests/overlays/dev || true

diff-prod: ## Diff prod overlay against cluster
	kubectl diff -k manifests/overlays/prod || true

deploy-dev: ## Deploy dev via Helm
	helm upgrade --install $(RELEASE) $(CHART) \
		-n $(NAMESPACE) --create-namespace \
		-f $(CHART)/values-dev.yaml

deploy-prod: ## Deploy prod via Helm (requires existing HF secret)
	helm upgrade --install $(RELEASE) $(CHART) \
		-n $(NAMESPACE) --create-namespace \
		-f $(CHART)/values-prod.yaml \
		--set secrets.existingSecret=llm-inference-hf-token

apply-dev: ## Apply dev Kustomize overlay
	kubectl apply -k manifests/overlays/dev

apply-prod: ## Apply prod Kustomize overlay
	kubectl apply -k manifests/overlays/prod

port-forward: ## Forward local port 8000 to the service
	kubectl port-forward -n $(NAMESPACE) svc/$(RELEASE) 8000:8000

test: ## Smoke test the OpenAI-compatible API
	@./scripts/smoke-test.sh

smoke: test

argocd-dev: ## Register ArgoCD Application (dev)
	kubectl apply -f argocd/application-dev.yaml

argocd-prod: ## Register ArgoCD Application (prod)
	kubectl apply -f argocd/application-prod.yaml
