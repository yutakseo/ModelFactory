FROM vllm/vllm-openai:v0.32.0-cu129

# The bundled torchcodec targets CUDA 13 and crashes the server at startup.
RUN uv pip uninstall --system torchcodec

COPY docker/vllm/path_guard.py /opt/modelfactory/path_guard.py
COPY docker/vllm/entrypoint.sh /opt/modelfactory/entrypoint.sh

ENV VLLM_NO_USAGE_STATS=1 \
    PYTHONPATH=/opt/modelfactory

ENTRYPOINT ["/bin/bash", "/opt/modelfactory/entrypoint.sh"]
