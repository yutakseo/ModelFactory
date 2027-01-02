# 기존 설치를 새 구조로 옮기기

`huggingface/workspace`, `huggingface/model_repository`, `huggingface/cache`를 쓰던
설치에만 필요한 안내입니다. 처음 설치한다면 [README](../README.md)만 보면 됩니다.

> [!WARNING]
> 아래 이동이 끝나기 전에는 새 `docker-compose.yaml`로 `docker compose up`을
> 실행하지 마세요. 새 경로에 폴더가 없으면 Docker가 빈 폴더를 만들고, 컨테이너에는
> 작업 파일과 모델이 없는 상태로 보입니다.

## 바뀌는 경로

| 이전 | 이후 | 컨테이너 안 경로 |
|---|---|---|
| `huggingface/workspace` | `workspace` | `/workspace` (그대로) |
| `huggingface/cache` | `cache/codex` | `/root/.codex` (그대로) |
| 컨테이너 안의 `/root/.claude`, `/root/.claude.json` | `cache/claude` | `/root/.claude` |
| `huggingface/model_repository/<비전 모델>` | `deployment/vision/<모델>` | `huggingface`: `/workspace/model_repository` → `/workspace/deployment/vision`<br>`triton`: `/models` (그대로) |
| 언어모델 (GGUF가 아닌 Hugging Face 형식) | `deployment/llm/<모델>/<버전>` | `vllm`: `/models` |

이미지는 새로 만들지 않습니다. `huggingface`는 쓰던 `mf-huggingface:1.0`을 그대로 쓰고,
`triton`과 `vllm`은 공식 이미지를 씁니다.

Triton에는 더 이상 `workspace/.cache/huggingface`가 연결되지 않습니다.

## 포트

Triton의 포트 번호는 `18000`(HTTP), `18001`(gRPC), `18002`(Metrics) 그대로입니다.
vLLM은 `18003`을 새로 씁니다.

## 1. 옮기기 전에 확인

새 버전을 받기 전에, 기존 저장소 폴더에서 실행합니다.

```bash
# 커밋하지 않은 수정이 있는지
git status

# 옛 경로를 쓰는 코드
grep -rnE "model_repository" huggingface/workspace \
  --include="*.py" --include="*.ipynb" --include="*.sh" \
  --include="*.yaml" --include="*.yml" --include="*.pbtxt" \
  --exclude-dir=.venv --exclude-dir=.cache

# Triton 모델이 Hugging Face 캐시나 모델 이름으로 가중치를 불러오는지
grep -rnE "\.cache/huggingface|from_pretrained|HF_HOME" \
  huggingface/model_repository \
  --include="*.py" --include="*.pbtxt" --include="*.json" --include="*.yaml"

# 새로 쓰는 vLLM 포트가 비어 있는지 (출력이 없어야 함)
ss -ltnH | grep -E ":18003\b"
```

- Triton 모델이 Hugging Face 캐시를 쓰고 있으면, 모델 파일을 먼저
  `deployment`로 내보내고 그 경로를 읽도록 고칩니다.
- `docker-compose.yaml`의 `10.210.0.0/24`가 사용 중인 네트워크와 겹치면 다른
  대역으로 바꿉니다.

## 2. 컨테이너에 직접 설치한 프로그램 정리

`huggingface` 컨테이너는 새로 만들어집니다. 이미지나 마운트 폴더에 없는 파일은
사라지고, 안에서 실행 중인 작업과 세션도 끝납니다.

```bash
docker diff huggingface | grep -vE "^. /(proc|sys|tmp|run|workspace)"
docker exec huggingface python -m pip freeze > ~/huggingface-pip.txt
```

필요한 파일은 `workspace`에 복사해 둡니다. Claude Code의 로그인과 대화 기록은 3단계에서
옮깁니다. 컨테이너 전체를 `docker commit`으로 백업하면 직접 설치한 프로그램의 크기만큼
디스크를 더 씁니다. 필요한 것이 작은 파일 몇 개라면 복사로 충분합니다.

## 3. 내리고 옮기기

컨테이너를 켜 둔 채 폴더를 옮기지 마세요. 먼저 멈추고 새 버전을 받습니다. 이때
`.gitignore`도 바뀌어, 아래에서 옮길 로그인 정보가 Git에 올라가지 않습니다.

```bash
docker stop huggingface triton
git pull
mkdir -p cache
```

Claude Code의 기록은 컨테이너 안에만 있으므로, **컨테이너를 지우기 전에** 복사합니다.

```bash
ls cache/claude            # 없다고 나와야 합니다
docker cp huggingface:/root/.claude cache/claude
docker cp huggingface:/root/.claude.json cache/claude/.claude.json

ls -la cache/claude        # .credentials.json, .claude.json, projects가 있어야 합니다
git status --short         # cache가 나오지 않아야 합니다
```

복사한 것을 확인한 뒤에만 컨테이너를 지우고 폴더를 옮깁니다.

```bash
docker rm huggingface triton
docker network rm modelfactory_default
mv huggingface/workspace workspace
mv huggingface/cache cache/codex
```

이전 Triton 이미지는 공식 이미지와 같은 것이므로, 공식 이름을 붙이면 다시 받지 않습니다.
이름만 하나 늘고 디스크는 더 쓰지 않습니다.

```bash
docker tag mf-triton-server:1.0 nvcr.io/nvidia/tritonserver:25.12-trtllm-python-py3
```

같은 디스크 안의 이동이라 모델 크기와 관계없이 금방 끝납니다. 컨테이너가 만든
폴더는 root 소유일 수 있어 `sudo`가 필요할 수 있습니다.

`workspace`나 `cache/codex`가 이미 있으면 `mv`가 그 안으로 폴더를 넣습니다. 먼저
비어 있는지 확인하고 지운 뒤 옮깁니다.

모델은 종류에 맞게 하나씩 옮깁니다.

```bash
# 비전 모델: config.pbtxt와 버전 폴더를 통째로
mv huggingface/model_repository/<모델> deployment/vision/<모델>

# 언어모델: Hugging Face 형식(config.json, *.safetensors)의 폴더를 버전 폴더로
mkdir -p deployment/llm/<모델>
mv <모델 파일이 있는 폴더> deployment/llm/<모델>/1
```

GGUF(`*.gguf`) 파일은 이 구성의 vLLM에서 쓸 수 없으므로 옮기지 않습니다. 원본은
그대로 두고, 서빙할 모델은 5단계에서 새로 받습니다.

## 4. 다시 켜고 확인

`--build`를 붙이지 않습니다. 붙이면 `huggingface` 이미지를 새로 만듭니다.

```bash
docker image inspect mf-huggingface:1.0 --format '{{.Created}}'   # 이미지가 있는지
docker compose up -d
docker compose logs huggingface    # 처음에는 Claude Code를 내려받습니다

docker exec huggingface ls /workspace
docker exec huggingface claude auth status
curl http://localhost:18000/v2/health/ready
```

이전 Claude 대화는 컨테이너의 같은 작업 폴더에서 `claude --resume`으로 이어 갑니다.

작업 파일과 모델이 모두 보이는지 확인한 뒤에만 남은 `huggingface/` 폴더를
정리합니다. 보관할 GGUF 파일이 있으면 먼저 `workspace`로 옮깁니다. 이 폴더는 실수로 커밋되지 않도록 `.gitignore`에 남겨 두었습니다.

## 5. 언어모델 받아서 켜기

Gemma 4 31B 4비트 모델을 받습니다. 23GB이고 로그인은 필요 없습니다.
이전 이미지의 `hf` 명령은 오류가 나므로 Python으로 받습니다.

```bash
df -h .
docker exec huggingface python -c "
from huggingface_hub import snapshot_download
snapshot_download(
    'google/gemma-4-31B-it-qat-w4a16-ct',
    revision='52f3f65bc7a02d555763bc923bd1d9094898219d',
    local_dir='/workspace/deployment/llm/gemma-4-31b/1',
)"
```

`.env.example`을 `.env`로 복사해 `LLM_MODEL=gemma-4-31b`와 `VLLM_API_KEY`를 정한 뒤
켭니다. GPU 메모리가 약 36GB 비어 있어야 합니다.

```bash
nvidia-smi
docker compose --profile llm up -d vllm
docker compose logs -f vllm

curl http://localhost:18003/v1/models -H "Authorization: Bearer <VLLM_API_KEY>"
```

## 되돌리기

1. `docker compose down`으로 컨테이너를 내립니다. `cache/claude`는 지우지 않습니다.
2. 옮긴 폴더를 `mv`로 원래 위치에 돌려놓습니다.
3. 이전 커밋으로 돌아가 `docker compose up -d`를 실행합니다. 이전 이미지는 그대로 남아
   있어 다시 만들지 않습니다.
