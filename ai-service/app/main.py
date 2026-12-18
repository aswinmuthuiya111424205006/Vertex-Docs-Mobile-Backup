from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

from app.api.chat import router as chat_router
from app.api.health import router as health_router
from app.api.ingest import router as ingest_router
from app.api.jobs import router as jobs_router
from app.api.translate_layout import router as translate_layout_router

app = FastAPI(
    title="Vertex Docs AI Service",
    description="Dedicated microservice for document text extraction, chunking, embeddings, and RAG question answering.",
    version="1.0.0",
)

# Internal microservice CORS config
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

# Mount API Routers
app.include_router(health_router)
app.include_router(ingest_router)
app.include_router(chat_router)
app.include_router(jobs_router)
app.include_router(translate_layout_router)


@app.get("/")
async def root():
    return {
        "name": "Vertex Docs AI Microservice",
        "status": "online",
        "docs": "/docs",
        "health": "/health",
    }


if __name__ == "__main__":
    import uvicorn
    from app.config import settings

    uvicorn.run("app.main:app", host=settings.HOST, port=settings.PORT, reload=False)
