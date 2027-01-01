FROM vllm/vllm-openai:v0.32.0-cu129

# The bundled torchcodec targets CUDA 13 and crashes the server at startup.
RUN uv pip uninstall --system torchcodec

ENV VLLM_NO_USAGE_STATS=1
