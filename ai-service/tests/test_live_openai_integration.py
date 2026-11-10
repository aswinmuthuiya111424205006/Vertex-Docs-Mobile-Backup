import asyncio
import time
import sys
import os

sys.path.insert(0, os.path.abspath(os.path.join(os.path.dirname(__file__), "..")))
from app.config import settings
from openai import AsyncOpenAI, APIError, RateLimitError, AuthenticationError

async def run_live_openai_check():
    print("=================================================")
    print("       Real OpenAI Live Integration Test         ")
    print("=================================================")
    print(f"OPENAI_API_KEY Configured: {settings.has_openai}")
    print(f"API Key Length: {len(settings.OPENAI_API_KEY or '')}")
    print(f"Target Embedding Model: {settings.EMBEDDING_MODEL}")
    print(f"Target Chat Model: {settings.CHAT_MODEL}")

    if not settings.has_openai:
        print("[FAIL] CRITICAL: No OPENAI_API_KEY configured in environment.")
        return

    client = AsyncOpenAI(api_key=settings.OPENAI_API_KEY, timeout=15.0)

    # 1. Test Authentication & Models List
    t0 = time.time()
    try:
        models = await client.models.list()
        t1 = time.time()
        print(f"[PASS] 1. Models List Authentication: HTTP 200 in {round((t1 - t0)*1000, 2)} ms")
    except AuthenticationError as e:
        t1 = time.time()
        print(f"[FAIL] 1. Models List Authentication (AuthenticationError): {e} in {round((t1 - t0)*1000, 2)} ms")
    except Exception as e:
        t1 = time.time()
        print(f"[WARN] 1. Models List ({type(e).__name__}): {e} in {round((t1 - t0)*1000, 2)} ms")

    # 2. Test Real Embedding Request (text-embedding-3-small)
    t0 = time.time()
    try:
        emb_res = await client.embeddings.create(
            model=settings.EMBEDDING_MODEL,
            input=["Vertex Docs Mobile Milestone 11 Real Embedding Test."]
        )
        t1 = time.time()
        emb_vec = emb_res.data[0].embedding
        print(f"[PASS] 2. Real Embedding: Model={emb_res.model}, Dim={len(emb_vec)}, PromptTokens={emb_res.usage.prompt_tokens}, TotalTokens={emb_res.usage.total_tokens}, Latency={round((t1 - t0)*1000, 2)} ms")
    except RateLimitError as e:
        t1 = time.time()
        print(f"[BLOCKED] 2. Real Embedding (RateLimitError - Insufficient Quota): {e} in {round((t1 - t0)*1000, 2)} ms")
    except Exception as e:
        t1 = time.time()
        print(f"[FAIL] 2. Real Embedding ({type(e).__name__}): {e} in {round((t1 - t0)*1000, 2)} ms")

    # 3. Test Real Chat Completion (gpt-4o-mini)
    t0 = time.time()
    try:
        chat_res = await client.chat.completions.create(
            model=settings.CHAT_MODEL,
            max_tokens=30,
            temperature=0.0,
            messages=[
                {"role": "system", "content": "You are a test assistant for Vertex Docs Mobile."},
                {"role": "user", "content": "Respond with the exact phrase: LIVE_OPENAI_CONFIRMED"}
            ]
        )
        t1 = time.time()
        reply = chat_res.choices[0].message.content.strip()
        print(f"[PASS] 3. Real Chat Completion: Model={chat_res.model}, Reply='{reply}', PromptTokens={chat_res.usage.prompt_tokens}, CompletionTokens={chat_res.usage.completion_tokens}, Latency={round((t1 - t0)*1000, 2)} ms")
    except RateLimitError as e:
        t1 = time.time()
        print(f"[BLOCKED] 3. Real Chat Completion (RateLimitError - Insufficient Quota): {e} in {round((t1 - t0)*1000, 2)} ms")
    except Exception as e:
        t1 = time.time()
        print(f"[FAIL] 3. Real Chat Completion ({type(e).__name__}): {e} in {round((t1 - t0)*1000, 2)} ms")

    print("=================================================")

def test_openai_credentials_configured():
    """Verify that credentials and models are configured without making blocking live requests during unit tests."""
    assert settings.has_openai is True
    assert len(settings.OPENAI_API_KEY) > 20
    assert settings.EMBEDDING_MODEL == "text-embedding-3-small"
    assert settings.CHAT_MODEL == "gpt-4o-mini"


if __name__ == "__main__":
    asyncio.run(run_live_openai_check())
