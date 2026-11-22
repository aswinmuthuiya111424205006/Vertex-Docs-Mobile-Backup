import os
from typing import Optional
from pydantic import BaseModel, model_validator


def _load_env_file():
    """Lightweight loader for ai-service/.env without external dependencies."""
    base_dir = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
    env_path = os.path.join(base_dir, ".env")
    if os.path.exists(env_path):
        with open(env_path, "r", encoding="utf-8") as f:
            for line in f:
                line = line.strip()
                if not line or line.startswith("#") or "=" not in line:
                    continue
                k, v = line.split("=", 1)
                k = k.strip()
                v = v.strip().strip("'\"")
                if k not in os.environ:
                    os.environ[k] = v


_load_env_file()


class Settings(BaseModel):
    HOST: str = os.getenv("HOST", "127.0.0.1")
    PORT: int = int(os.getenv("PORT", "8000"))
    ENVIRONMENT: str = os.getenv("ENVIRONMENT", os.getenv("NODE_ENV", "development"))
    INTERNAL_SERVICE_SECRET: str = os.getenv("INTERNAL_SERVICE_SECRET", "")
    OPENAI_API_KEY: Optional[str] = os.getenv("OPENAI_API_KEY")
    AI_PROVIDER: str = os.getenv("AI_PROVIDER", "ollama").lower()  # "openai" | "ollama" | "local"
    EMBEDDING_PROVIDER: str = os.getenv("EMBEDDING_PROVIDER", "ollama").lower()  # "openai" | "ollama" | "local" | "minilm"
    OLLAMA_BASE_URL: str = os.getenv(
        "OLLAMA_BASE_URL", os.getenv("LOCAL_LLM_BASE_URL", "http://localhost:11434")
    )
    OLLAMA_CHAT_MODEL: str = os.getenv(
        "OLLAMA_CHAT_MODEL", os.getenv("LOCAL_LLM_MODEL", "qwen2.5:1.5b")
    )
    OLLAMA_EMBEDDING_MODEL: str = os.getenv("OLLAMA_EMBEDDING_MODEL", "all-minilm")
    LOCAL_LLM_BASE_URL: str = os.getenv("LOCAL_LLM_BASE_URL", "http://localhost:11434")
    LOCAL_LLM_MODEL: str = os.getenv("LOCAL_LLM_MODEL", "qwen2.5:1.5b")
    LOCAL_EMBEDDING_MODEL: str = os.getenv("LOCAL_EMBEDDING_MODEL", "all-minilm")
    EMBEDDING_MODEL: str = os.getenv("EMBEDDING_MODEL", "text-embedding-3-small")
    CHAT_MODEL: str = os.getenv("CHAT_MODEL", "gpt-4o-mini")
    MAX_FILE_SIZE_BYTES: int = int(os.getenv("MAX_FILE_SIZE_BYTES", str(25 * 1024 * 1024)))  # 25 MB
    CHUNK_TARGET_TOKENS: int = 600
    CHUNK_OVERLAP_TOKENS: int = 80
    TOP_K_RETRIEVAL: int = 5
    SIMILARITY_THRESHOLD: float = float(os.getenv("SIMILARITY_THRESHOLD", "0.15"))

    @property
    def has_openai(self) -> bool:
        return bool(self.OPENAI_API_KEY and len(self.OPENAI_API_KEY.strip()) > 0)

    @property
    def is_openai_ai(self) -> bool:
        return self.AI_PROVIDER == "openai" and self.has_openai

    @property
    def is_ollama_ai(self) -> bool:
        return self.AI_PROVIDER == "ollama"

    @property
    def is_local_ai(self) -> bool:
        return self.AI_PROVIDER == "local" or (self.AI_PROVIDER == "openai" and not self.has_openai)

    @property
    def is_openai_embedding(self) -> bool:
        return self.EMBEDDING_PROVIDER == "openai" and self.has_openai

    @property
    def is_ollama_embedding(self) -> bool:
        return self.EMBEDDING_PROVIDER == "ollama"

    @property
    def active_embedding_model(self) -> str:
        if self.is_openai_embedding:
            return self.EMBEDDING_MODEL
        if self.is_ollama_embedding:
            return self.OLLAMA_EMBEDDING_MODEL
        return self.LOCAL_EMBEDDING_MODEL

    @property
    def active_chat_model(self) -> str:
        if self.is_openai_ai:
            return self.CHAT_MODEL
        if self.is_ollama_ai:
            return f"ollama/{self.OLLAMA_CHAT_MODEL}"
        return "local-grounded-rag"

    @property
    def IS_PRODUCTION(self) -> bool:
        return self.ENVIRONMENT.lower() == "production"

    @model_validator(mode="after")
    def validate_secrets(self) -> "Settings":
        secret = (self.INTERNAL_SERVICE_SECRET or "").strip()
        if not secret or len(secret) < 32:
            if self.IS_PRODUCTION or self.ENVIRONMENT != "test":
                raise ValueError(
                    "INTERNAL_SERVICE_SECRET is required and must be at least 32 characters long."
                )
        return self


settings = Settings()
