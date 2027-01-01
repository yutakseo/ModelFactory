from http import HTTPStatus

from starlette.responses import JSONResponse
from starlette.types import ASGIApp, Receive, Scope, Send

API_PREFIX = "/v1/"
HEALTH_PATH = "/health"
GUARDED_TYPES = ("http", "websocket")


class PathGuard:
    """vLLM only checks the API key on some paths, so block all the others."""

    def __init__(self, app: ASGIApp) -> None:
        self.app: ASGIApp = app

    async def __call__(self, scope: Scope, receive: Receive, send: Send) -> None:
        if scope["type"] not in GUARDED_TYPES or self.allowPath(scope["path"]):
            await self.app(scope, receive, send)
            return
        response = JSONResponse({"error": "Not Found"}, HTTPStatus.NOT_FOUND)
        await response(scope, receive, send)

    @staticmethod
    def allowPath(path: str) -> bool:
        return path == HEALTH_PATH or path.startswith(API_PREFIX)
