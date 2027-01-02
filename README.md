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

| 서비스 | 역할 | 이미지 | 실행 |
|---|---|---|---|
| `huggingface` | 모델 개발, 학습, 변환 | `mf-huggingface:1.0` (공식 `pytorch/pytorch`에 도구를 더한 것) | 기본 |
| `triton` | 비전 모델 서빙 | `mf-triton-server:1.0` (공식 `nvcr.io/nvidia/tritonserver:25.12-trtllm-python-py3`) | 기본 |
| `vllm` | 언어모델 서빙 (OpenAI 호환 API) | `mf-vllm:1.0` (공식 `vllm/vllm-openai:v0.32.0-cu129`) | `--profile llm` |

이미지와 버전은 서비스마다 `docker/<서비스>/Dockerfile`에서 관리합니다. `triton`과
`vllm`의 Dockerfile은 공식 이미지를 지정하는 `FROM` 한 줄이라, 공식 이미지 외에 디스크를
더 쓰지 않습니다. 서버에 `mf-huggingface:1.0`이 이미 있으면 다시 만들지 않습니다.

vLLM은 언어모델을 띄워 두고 API로 답하게 하는 서버입니다. 여러 요청을 묶어서
처리하고 반복되는 지시문의 계산을 재사용하므로 에이전트에 적합합니다.

## 디렉터리 구조

```text
.
├── docker-compose.yaml
├── requirements.txt               # huggingface 이미지의 Python 패키지
├── .env.example                   # 환경 변수 예시
├── docker/
│   ├── huggingface/               # Dockerfile, 시작 스크립트
│   ├── triton/                    # Dockerfile
│   └── vllm/                      # Dockerfile, 시작 스크립트, 키 검사와 주소 제한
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
    ├── claude/                    # Claude Code 프로그램, 로그인, 대화 기록, 삭제 금지
    ├── triton/                    # 지워도 다시 생성
    └── vllm/                      # 지워도 다시 생성
```

## 볼륨

| 호스트 경로 | `huggingface` | `triton` | `vllm` |
|---|---|---|---|
| `./workspace` | `/workspace` | - | - |
| `./deployment` | `/workspace/deployment` | - | - |
| `./deployment/vision` | - | `/models` (읽기 전용) | - |
| `./deployment/llm` | - | - | `/models` (읽기 전용) |
| `./cache/codex` | `/root/.codex` | - | - |
| `./cache/claude` | `/root/.claude` | - | - |
| `./cache/claude/install` | `/root/.local/share/claude` | - | - |
| `./cache/triton` | - | `/root/.cache` | - |
| `./cache/vllm` | - | - | `/root/.cache` |
| `/mnt/datasets` | `/workspace/datasets` | - | - |

## 네트워크와 포트

모든 컨테이너는 `modelfactory` 네트워크에서 이름으로 서로를 부릅니다. 예를 들어
`huggingface` 안에서는 `http://triton:8000`과 `http://vllm:8000/v1`을 씁니다.

| 호스트 포트 | 컨테이너 | 용도 | 접속 범위 |
|---:|---|---|---|
| `18000` | `triton:8000` | HTTP API | 외부 기기 |
| `18001` | `triton:8001` | gRPC API | 외부 기기 |
| `18002` | `triton:8002` | Prometheus Metrics | 외부 기기 |
| `18003` | `vllm:8000` | 언어모델 API (API 키 필요) | 외부 기기 |

네트워크 대역 `10.210.0.0/24`가 사용 중인 네트워크와 겹치면
`docker-compose.yaml`의 `networks`에서 바꿉니다.

## 시작하기

```bash
cp .env.example .env
docker compose up -d
```

`huggingface`와 `triton`이 켜집니다. 처음 실행하면 공식 이미지를 받고
각 Dockerfile로 이미지를 준비합니다. `.env`는 Git에 올라가지 않습니다.

| 변수 | 용도 |
|---|---|
| `HF_TOKEN` | 비공개 또는 gated 모델을 받을 때 |
| `LLM_MODEL` | 서빙할 `deployment/llm` 아래의 폴더 이름 |
| `VLLM_API_KEY` | vLLM을 호출할 때 필요한 키. 비어 있으면 vLLM이 시작하지 않음 |

동작을 확인합니다.

```bash
docker exec huggingface python -c \
  "import torch; print(torch.cuda.is_available()); print(torch.cuda.get_device_name(0))"
curl http://localhost:18000/v2/health/ready
```

컨테이너에 접속하거나 로그를 볼 때는 다음을 씁니다. 로그는 컨테이너마다 최대
150MB까지 보관합니다.

```bash
docker exec -it huggingface bash
docker compose logs -f triton
```

서비스를 종료해도 호스트의 모델과 캐시는 그대로 남습니다.

```bash
docker compose --profile llm down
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
curl http://localhost:18000/v2/health/ready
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

`hf` 명령이 오류를 내는 이전 이미지를 쓰고 있다면 [이전 안내](docs/migration.md)의 5단계처럼
Python으로 받습니다.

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
docker compose --profile llm up -d vllm
docker compose logs -f vllm
```

```bash
curl http://localhost:18003/v1/chat/completions \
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
그래서 컨테이너가 시작할 때 `docker/vllm/entrypoint.sh`가 지웁니다. 이미지 버전은
`docker/vllm/Dockerfile`에서 바꿉니다.

## 다른 기기에서 호출하기

노트북이나 센서는 `http://<서버 주소>:18000`의 Triton으로 이미지를 보내고, 언어모델은
`http://<서버 주소>:18003/v1`로 부릅니다.

- **Triton은 기본 상태에서 누가 호출하는지 확인하지 않습니다.** `18000`~`18002`에
  닿는 기기는 모두 쓸 수 있습니다.
- **vLLM은 API 키를 확인합니다.** vLLM 자체는 일부 주소에서 키를 확인하지 않으므로,
  `docker/vllm/path_guard.py`가 `/v1/`과 `/health` 외의 주소를 막습니다.
- **모든 포트가 암호화되지 않습니다.** 같은 네트워크에서 키와 이미지를 엿볼
  수 있습니다.
- **인터넷에서 접속하려면 공유기 포트를 열기 전에** Tailscale 같은 VPN이나 HTTPS와 키
  확인을 맡을 게이트웨이를 먼저 정합니다.

Docker가 연 포트에는 `ufw` 같은 방화벽의 규칙이 적용되지 않을 수 있습니다. 특정 주소만
허용하려면 서버에서 `DOCKER-USER` 체인에 규칙을 넣습니다. 재부팅하면 사라지므로 계속
쓰려면 따로 저장해야 합니다. 규칙은 포트마다 하나씩 넣습니다.

```bash
sudo iptables -I DOCKER-USER -p tcp -m conntrack --ctorigdstport 18000 \
  --ctdir ORIGINAL ! -s <허용할 주소 또는 대역> -j DROP
```

서버 안에서만 쓰려면 `docker-compose.yaml`의 포트 앞에 `127.0.0.1:`을 붙입니다.

## 이미지 버전 변경

`docker/triton/Dockerfile`이나 `docker/vllm/Dockerfile`의 `FROM`을 고친 뒤 그 서비스만
다시 빌드합니다. 서비스 이름을 빼고 `--build`를 쓰면 `huggingface`까지 새로 만듭니다.

```bash
docker compose up -d --build triton
docker compose --profile llm up -d --build vllm
```

## 의존성 변경

`requirements.txt`를 바꾼 뒤에만 이미지를 다시 빌드합니다. 새 이미지만큼 디스크를 더
쓰고, 이름을 잃은 이전 이미지는 `docker image ls --filter dangling=true`로 확인할 수 있습니다. 컨테이너가 새로 만들어지므로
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
- Claude Code는 이미지가 아니라 `cache/claude`에 설치됩니다. 로그인과 대화 기록도 여기에
  있습니다. 설치 파일이 없으면 컨테이너가 시작할 때 내려받고(약 330MB), 그다음부터는 그대로
  씁니다. 컨테이너를 새로 만들어도 `claude --resume`으로 이전 대화를 이어 갈 수 있습니다.
