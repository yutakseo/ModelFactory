# ModelFactory Docker Workspace

![ModelFactory AI model workshop](assets/modelfactory-hero_title.png)

PyTorch와 Hugging Face로 모델을 만들고, 비전 모델은 NVIDIA Triton으로,
언어모델은 vLLM으로 서빙하는 Docker Compose 환경입니다.

> [!WARNING]
> **이전 구조(`huggingface/workspace`, `huggingface/model_repository`)로 쓰던
> 서버에서는 바로 실행하지 마세요.** 새 Compose가 연결하는 폴더가 아직 없어서
> 컨테이너가 빈 상태로 만들어집니다. 먼저 [이전 안내](docs/migration.md)대로 폴더를
> 옮겨야 합니다.

## 모델이 서빙되기까지

```text
workspace/             deployment/                서빙
모델 제작, 실험   →    vision/<모델>/<버전>   →   triton
                  →    llm/<모델>/<버전>      →   vllm
```

1. `huggingface` 컨테이너의 `/workspace`에서 모델을 만들고 실험합니다.
2. 완성한 모델만 `deployment`로 복사합니다.
3. 서빙 컨테이너는 `deployment`만 읽습니다. 실험 중인 파일을 고쳐도 서빙 중인
   모델은 바뀌지 않습니다.

## 사전 요구사항

- Docker 및 Docker Compose
- NVIDIA GPU 드라이버와 NVIDIA Container Toolkit
- 호스트 데이터셋 경로 `/mnt/datasets` (사용하지 않으면 Compose에서 제거 가능)

## 서비스

| 서비스 | 역할 | 베이스 이미지 | 실행 |
|---|---|---|---|
| `huggingface` | 모델 개발, 학습, 변환 | `pytorch/pytorch:2.11.0-cuda12.8-cudnn9-devel` | 기본 |
| `triton` | 비전 모델 서빙 | `nvcr.io/nvidia/tritonserver:25.12-trtllm-python-py3` | 기본 |
| `vllm` | 언어모델 서빙 (OpenAI 호환 API) | `vllm/vllm-openai:v0.32.0-cu129` | `--profile llm` |
| `gateway` | 인터넷에서 호출할 때의 입구 | `caddy:2.11` | `--profile public` |

vLLM은 언어모델을 띄워 두고 API로 답하게 하는 서버입니다. 여러 요청을 묶어서
처리하고 반복되는 지시문의 계산을 재사용하므로 에이전트에 적합합니다.

## 디렉터리 구조

```text
.
├── docker-compose.yaml
├── requirements.txt               # huggingface 이미지의 Python 패키지
├── .env.example                   # 환경 변수 예시
├── docker/
│   ├── huggingface/Dockerfile
│   ├── triton/Dockerfile
│   ├── vllm/Dockerfile
│   └── gateway/                   # Dockerfile, Caddyfile
├── docs/migration.md              # 이전 구조에서 옮기는 방법
├── workspace/                     # 모델 제작, 실험 (Git 제외)
├── deployment/                    # 서빙할 모델
│   ├── vision/<모델>/
│   │   ├── config.pbtxt           # Triton 설정 (Git 포함)
│   │   └── 1/, 2/                 # 모델 파일 (Git 제외)
│   └── llm/<모델>/
│       ├── config.yaml            # vLLM 설정 (Git 포함)
│       └── 1/, 2/                 # 모델 파일 (Git 제외)
└── cache/                         # 실행 중 생기는 파일 (Git 제외)
    ├── codex/                     # Codex 데이터와 로그인 정보, 삭제 금지
    ├── triton/                    # 지워도 다시 생성
    ├── vllm/                      # 지워도 다시 생성
    └── gateway/                   # HTTPS 인증서
```

## 볼륨

| 호스트 경로 | `huggingface` | `triton` | `vllm` | `gateway` |
|---|---|---|---|---|
| `./workspace` | `/workspace` | - | - | - |
| `./deployment` | `/workspace/deployment` | - | - | - |
| `./deployment/vision` | - | `/models` (읽기 전용) | - | - |
| `./deployment/llm` | - | - | `/models` (읽기 전용) | - |
| `./cache/codex` | `/root/.codex` | - | - | - |
| `./cache/triton` | - | `/root/.cache` | - | - |
| `./cache/vllm` | - | - | `/root/.cache` | - |
| `./cache/gateway` | - | - | - | `/data` |
| `/mnt/datasets` | `/workspace/datasets` | - | - | - |

## 네트워크와 포트

모든 컨테이너는 `modelfactory` 네트워크에서 이름으로 서로를 부릅니다. 예를 들어
`huggingface` 안에서는 `http://triton:8000`과 `http://vllm:8000/v1`을 씁니다.

| 호스트 포트 | 컨테이너 | 용도 | 접속 범위 |
|---:|---|---|---|
| `18000` | `gateway:443` | 외부 호출 (HTTPS) | 외부, 켰을 때만 |
| `18001` | `triton:8000` | HTTP API | 서버 안 |
| `18002` | `triton:8001` | gRPC API | 서버 안 |
| `18003` | `triton:8002` | Prometheus Metrics | 서버 안 |
| `18004` | `vllm:8000` | 언어모델 API | 서버 안 |

다른 PC에서는 SSH 터널로 접속합니다.

```bash
ssh -L 18001:localhost:18001 -L 18004:localhost:18004 <서버>
```

네트워크 대역 `10.210.0.0/24`가 사용 중인 네트워크와 겹치면
`docker-compose.yaml`의 `networks`에서 바꿉니다.

## 시작하기

```bash
cp .env.example .env
docker compose up -d --build
```

`huggingface`와 `triton`이 켜집니다. `.env`는 Git에 올라가지 않습니다.

| 변수 | 용도 |
|---|---|
| `HF_TOKEN` | 비공개 또는 gated 모델을 받을 때 |
| `LLM_MODEL` | 서빙할 `deployment/llm` 아래의 폴더 이름 |
| `VLLM_API_KEY` | vLLM을 호출할 때 필요한 키. 비우면 인증 없이 열림 |
| `GATEWAY_DOMAIN`, `GATEWAY_API_KEY` | `gateway`를 켤 때만 |

동작을 확인합니다.

```bash
docker exec huggingface python -c \
  "import torch; print(torch.cuda.is_available()); print(torch.cuda.get_device_name(0))"
curl http://localhost:18001/v2/health/ready
```

컨테이너에 접속하거나 로그를 볼 때는 다음을 씁니다. 로그는 컨테이너마다 최대
150MB까지 보관합니다.

```bash
docker exec -it huggingface bash
docker compose logs -f triton
```

서비스를 종료해도 호스트의 모델과 캐시는 그대로 남습니다.

```bash
docker compose --profile llm --profile public down
```

## 비전 모델 배포 (Triton)

버전 폴더의 이름은 `1`, `2`처럼 숫자로 씁니다. Triton은 `v1`이나 `01` 같은 이름을
무시합니다.

```text
deployment/vision/<모델>/
├── config.pbtxt
└── 1/
    └── <모델 파일>
```

Triton은 시작할 때 모델을 읽으므로, 새 모델이나 버전을 넣은 뒤 재시작합니다.

```bash
docker compose restart triton
curl http://localhost:18001/v2/health/ready
```

## 언어모델 배포 (vLLM)

### 1. 모델 내보내기

Hugging Face 형식(`config.json`, 토크나이저, `*.safetensors`)의 폴더를
`deployment/llm/<모델>/<버전>`에 넣습니다. 아래 명령은 `huggingface` 컨테이너 안에서
실행합니다.

```bash
# 직접 만든 모델
mkdir -p /workspace/deployment/llm/<모델>
cp -rL /workspace/<결과 폴더> /workspace/deployment/llm/<모델>/.1.tmp
mv /workspace/deployment/llm/<모델>/.1.tmp /workspace/deployment/llm/<모델>/1

# Hugging Face에서 바로 받기
hf download google/gemma-4-31B-it-qat-w4a16-ct \
  --local-dir /workspace/deployment/llm/gemma-4-31b/1
```

Ollama나 llama.cpp에서 쓰는 GGUF 파일은 이 구성의 vLLM에서 쓸 수 없습니다. 위의
Gemma 4 31B 4비트 모델은 23GB이고 로그인 없이 받을 수 있습니다.

Hugging Face 캐시의 `snapshots` 폴더에는 실제 파일이 아니라 심볼릭 링크가 들어
있습니다. 캐시에서 복사할 때는 `cp -rL`로 실제 파일을 복사해야 서빙 컨테이너에서
링크가 끊기지 않습니다.

### 2. 설정 작성

[`deployment/llm/gemma-4-31b/config.yaml`](deployment/llm/gemma-4-31b/config.yaml)을
참고해 모델 폴더에 `config.yaml`을 만듭니다. 항목은 `vllm serve`의 옵션 이름과
같습니다.

| 항목 | 의미 |
|---|---|
| `model` | 서빙할 버전의 경로. 예: `/models/gemma-4-31b/1` |
| `max-model-len` | 한 대화에서 쓸 수 있는 최대 토큰 수 |
| `gpu-memory-utilization` | vLLM이 차지할 GPU 메모리 비율 |
| `limit-mm-per-prompt` | 요청 하나에 넣을 수 있는 이미지와 영상 수. `0`이면 받지 않음 |
| `tool-call-parser`, `chat-template` | 에이전트의 도구 호출 형식. 모델마다 다름 |

예시 설정은 48GB GPU에서 다른 작업이 9.5GB를 쓰는 상태로 시험한 값입니다. 이미지와
영상 입력을 꺼서 컨텍스트를 64K까지 쓰고, GPU 메모리의 73%(약 35GB)를 차지합니다.
다른 작업이 더 많이 쓰고 있으면 시작하지 못합니다.

- 시작할 때 GPU 메모리가 부족하다고 나오면 `gpu-memory-utilization`을 낮추거나 다른
  작업을 끕니다.
- 이미지를 입력하려면 `limit-mm-per-prompt`의 `image`를 `1` 이상으로 바꾸고
  `max-model-len`을 `32768`로 낮춥니다. 이 길이는 이미지 입력을 켠 채
  `gpu-memory-utilization` `0.70`에서 동작했습니다.

### 3. 실행과 호출

`.env`의 `LLM_MODEL`과 `VLLM_API_KEY`를 정한 뒤 실행합니다.

```bash
docker compose --profile llm up -d --build vllm
docker compose logs -f vllm
```

```bash
curl http://localhost:18004/v1/chat/completions \
  -H "Authorization: Bearer <VLLM_API_KEY>" \
  -H "Content-Type: application/json" \
  -d '{"model": "gemma-4-31b", "messages": [{"role": "user", "content": "안녕"}]}'
```

### 4. 버전 바꾸기

새 버전을 `2` 폴더에 넣고 `config.yaml`의 `model`을 `/models/<모델>/2`로 고친 뒤
재시작합니다. 되돌릴 때는 `1`로 바꿉니다.

```bash
docker compose --profile llm restart vllm
```

### 드라이버와 이미지

`v0.32.0-cu129`는 CUDA 12용 이미지입니다. 이후의 vLLM 이미지는 CUDA 13용이며
기본적으로 580 이상의 드라이버가 필요합니다. 이 이미지는 RTX A6000과 드라이버
570에서 동작을 확인했습니다.

이미지에 든 `torchcodec`은 CUDA 13용이라 그대로 두면 서버가 시작하자마자 꺼집니다.
그래서 `docker/vllm/Dockerfile`에서 지웁니다. 버전도 이 파일에서 바꿉니다.

## 인터넷에서 호출하기 (선택)

`triton`과 `vllm`을 직접 열지 않고 `gateway`만 엽니다. `gateway`는 API 키를
확인하고 아래 추론 주소만 통과시킵니다.

- `/v2/models/<모델>/infer`, `/v2/models/<모델>/versions/<버전>/infer`
- `/v1/chat/completions`, `/v1/models`

요청은 IP마다 분당 60회, 크기는 20MB로 제한합니다. `docker/gateway/Caddyfile`에서
바꿀 수 있습니다.

1. 도메인이 서버의 외부 IP를 가리키게 합니다.
2. 공유기나 방화벽에서 외부 `443`을 서버의 `18000`으로 연결합니다. 외부 포트가
   `443`이 아니면 HTTPS 인증서를 자동으로 발급받지 못합니다.
3. `.env`에 `GATEWAY_DOMAIN`과 긴 무작위 `GATEWAY_API_KEY`를 넣습니다.
4. `docker compose --profile public up -d --build gateway`로 켭니다.

```bash
curl https://<도메인>/v2/models/<모델>/infer \
  -H "Authorization: Bearer <GATEWAY_API_KEY>" \
  -H "Content-Type: application/json" \
  -d @request.json
```

## 의존성 변경

`requirements.txt`를 바꾼 뒤 이미지를 다시 빌드합니다. 컨테이너가 새로 만들어지므로
안에서 직접 설치한 패키지는 사라집니다.

```bash
docker compose up -d --build huggingface
```

## 참고사항

- 여러 서비스가 같은 GPU를 쓰면 GPU 메모리가 부족할 수 있습니다.
- `shm_size`는 호스트의 실제 메모리 용량에 맞게 조절해야 합니다.
- `ipc: host`는 PyTorch 멀티프로세싱에 유용하지만 컨테이너 격리 수준을 낮춥니다.
- Codex 실행 파일과 데이터는 `cache/codex`에 있습니다. 빈 폴더로 처음 실행하면
  이미지에 보관된 기본 설치 파일로 초기화합니다.
