#!/usr/bin/env bash
# Smoke test for the vLLM OpenAI-compatible API
set -euo pipefail

BASE_URL="${BASE_URL:-http://localhost:8000}"
MAX_RETRIES="${MAX_RETRIES:-30}"
RETRY_INTERVAL="${RETRY_INTERVAL:-10}"

echo "==> Waiting for ${BASE_URL}/health ..."
for i in $(seq 1 "$MAX_RETRIES"); do
  if curl -sf "${BASE_URL}/health" > /dev/null 2>&1; then
    echo "    Health check passed (attempt ${i})"
    break
  fi
  if [[ "$i" -eq "$MAX_RETRIES" ]]; then
    echo "ERROR: Service not ready after ${MAX_RETRIES} attempts"
    exit 1
  fi
  sleep "$RETRY_INTERVAL"
done

echo "==> Listing models ..."
curl -sf "${BASE_URL}/v1/models" | python3 -m json.tool

echo "==> Chat completion ..."
curl -sf "${BASE_URL}/v1/chat/completions" \
  -H "Content-Type: application/json" \
  -d '{
    "model": "TinyLlama/TinyLlama-1.1B-Chat-v1.0",
    "messages": [{"role": "user", "content": "Say hello in one word."}],
    "max_tokens": 16,
    "temperature": 0.1
  }' | python3 -m json.tool

echo "==> All smoke tests passed."
