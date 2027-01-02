#!/bin/bash
set -euo pipefail

if [[ ! "${VLLM_API_KEY:-}" =~ [^[:space:]] ]]; then
  echo "VLLM_API_KEY is empty. Set it in .env before starting vLLM." >&2
  exit 1
fi

# The bundled torchcodec targets CUDA 13 and crashes the server at startup.
uv pip uninstall --system torchcodec

exec vllm serve "$@" --middleware path_guard.PathGuard
