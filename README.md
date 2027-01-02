# ModelFactory

![ModelFactory](assets/modelfactory-hero_title.png)

AI 모델을 만들고 API로 서빙하는 Docker Compose 환경입니다.

## 동작 원리

```text
workspace  →  deployment/vision  →  triton  →  :18000
모델 제작  →  deployment/llm     →  vllm    →  :18003
```

1. `huggingface` 컨테이너의 `workspace`에서 모델을 만듭니다.
2. 완성한 모델을 `deployment`에 복사합니다.
3. 비전 모델은 `triton`이, 언어모델은 `vllm`이 읽어 API로 제공합니다.

| 컨테이너 | 역할 | 포트 |
|---|---|---|
| `huggingface` | 모델 학습, 변환 | 없음 |
| `triton` | 비전 모델 서빙 | `18000` HTTP, `18001` gRPC, `18002` 상태 측정 |
| `vllm` | 언어모델 서빙 (OpenAI 호환 API) | `18003` |

## 구조

```text
ModelFactory/
├── docker-compose.yaml
├── requirements.txt          # huggingface의 Python 패키지
├── .env.example              # 환경 변수 예시
├── docker/                   # 컨테이너별 Dockerfile
│   ├── huggingface/
│   ├── triton/
│   └── vllm/
├── workspace/                # 모델 제작, 실험
├── deployment/               # 서빙할 모델
│   ├── vision/<모델>/
│   │   ├── config.pbtxt      # Triton 설정
│   │   └── 1/                # 버전별 모델 파일
│   └── llm/<모델>/
│       ├── config.yaml       # vLLM 설정
│       └── 1/                # 버전별 모델 파일
└── cache/                    # 컨테이너 데이터 (지우지 않음)
```

## 사용법

### 시작과 종료

```bash
cp .env.example .env                        # 처음 한 번, VLLM_API_KEY 입력

docker compose up -d                        # huggingface, triton 시작
docker compose --profile llm up -d vllm     # vllm 시작
docker compose --profile llm stop vllm      # vllm만 종료
docker compose --profile llm stop           # 모두 종료
```

### 상태 확인

```bash
docker compose ps
docker compose logs -f triton
docker exec -it huggingface bash            # 컨테이너 접속
```

### 비전 모델 배포

`deployment/vision/<모델>/`에 `config.pbtxt`와 버전 폴더 `1/`을 넣고 다시 시작합니다.

```bash
docker compose restart triton
curl http://localhost:18000/v2/health/ready
curl http://localhost:18000/v2/models/<모델>/infer \
  -H "Content-Type: application/json" -d @request.json
```

### 언어모델 배포

모델을 `deployment/llm/<모델>/1/`에 받습니다.

```bash
docker exec huggingface python -c "
from huggingface_hub import snapshot_download
snapshot_download('google/gemma-4-31B-it-qat-w4a16-ct',
                  local_dir='/workspace/deployment/llm/gemma-4-31b/1')"
```

`deployment/llm/<모델>/config.yaml`을 작성하고, `.env`의 `LLM_MODEL`에 모델 폴더 이름을
적은 뒤 시작합니다.

```bash
docker compose --profile llm up -d vllm
curl http://localhost:18003/v1/chat/completions \
  -H "Authorization: Bearer <VLLM_API_KEY>" \
  -H "Content-Type: application/json" \
  -d '{"model": "gemma-4-31b", "messages": [{"role": "user", "content": "안녕"}]}'
```

### 모델 버전 변경

새 버전을 `2/` 폴더에 넣고 다시 시작합니다. 언어모델은 `config.yaml`의 `model` 경로도
`2`로 바꿉니다.

```bash
docker compose restart triton
docker compose --profile llm restart vllm
```

### 이미지 버전 변경

`docker/<컨테이너>/Dockerfile`을 고친 뒤 그 컨테이너만 다시 빌드합니다.

```bash
docker compose up -d --build triton
```
