#!/bin/bash
set -euo pipefail

if [[ ! "${VLLM_API_KEY:-}" =~ [^[:space:]] ]]; then
  echo "VLLM_API_KEY is empty. Set it in .env before starting vLLM." >&2
  exit 1
fi

exec vllm serve "$@" --middleware path_guard.PathGuard
