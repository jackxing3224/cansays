from fastapi import APIRouter

from app.api import auth, stream, torrents

api_router = APIRouter()
api_router.include_router(auth.router)
api_router.include_router(torrents.router)
api_router.include_router(stream.router)
api_router.include_router(stream.download_router)
