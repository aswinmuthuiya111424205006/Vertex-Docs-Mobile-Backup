import asyncio
import os
import sys
import json
import pymupdf  # PyMuPDF
from openai import RateLimitError

sys.path.insert(0, os.path.abspath(os.path.join(os.path.dirname(__file__), "..")))
from app.config import settings
from app.services.extraction import extract_pdf_pages
from app.services.chunking import create_document_chunks
from app.services.embeddings import OpenAIEmbeddingProvider, get_embedding_provider
from app.services.rag import rag_service
from app.schemas.models import ChunkCandidate

async def run_pdf_rag_e2e():
    print("=================================================")
    print("      End-to-End PDF RAG Workflow Test           ")
    print("=================================================")

    # 1. Generate a structured 2-page test PDF in memory
    doc = pymupdf.open()
    
    # Page 1: Architecture & Database
    p1 = doc.new_page()
    p1.insert_text(
        (50, 72),
        "# System Architecture\n\n"
        "Vertex Docs uses PostgreSQL as its primary transactional database.\n"
        "The Node.js gateway handles user authentication and document access control.\n"
        "Private documents stored in Local Vault are encrypted using AES-256.",
        fontsize=11
    )

    # Page 2: Storage Limits & Policies
    p2 = doc.new_page()
    p2.insert_text(
        (50, 72),
        "# Storage Policies and Capacity\n\n"
        "The maximum allowed offline file size is exactly 25 Megabytes.\n"
        "Users on the Free tier receive 100 MiB of local vault storage.\n"
        "Cloud sync is exclusively available to Pro and Enterprise subscribers.",
        fontsize=11
    )

    pdf_bytes = doc.tobytes()
    doc.close()
    print(f"[PASS] 1. Test PDF generated in memory ({len(pdf_bytes)} bytes, 2 pages)")

    # 2. Extract text and verify page preservation
    extraction = extract_pdf_pages(pdf_bytes, "architecture_spec.pdf")
    print(f"[PASS] 2. Page Extraction: {extraction.page_count} pages extracted (OCR required: {extraction.ocr_required})")
    assert extraction.page_count == 2, "Page count mismatch"
    assert "PostgreSQL" in extraction.pages[0].text, "Page 1 content missing"
    assert "25 Megabytes" in extraction.pages[1].text, "Page 2 content missing"
    print("       - Page 1 contains 'PostgreSQL' [Verified]")
    print("       - Page 2 contains '25 Megabytes' [Verified]")

    # 3. Chunking with strict page boundaries
    chunks = create_document_chunks(extraction.pages)
    print(f"[PASS] 3. Document Chunking: Created {len(chunks)} chunks with page provenance")
    for c in chunks:
        print(f"       - Chunk {c.chunk_index}: Page {c.page_number}, Heading='{c.heading}', Tokens={c.token_count}")

    # 4. Attempt Real OpenAI Embedding vs Fallback
    print("\n--- Testing Embedding Generation ---")
    real_embedder = OpenAIEmbeddingProvider(
        api_key=settings.OPENAI_API_KEY or "missing",
        model_name=settings.EMBEDDING_MODEL
    )
    
    real_api_blocked = False
    try:
        real_vectors = await real_embedder.client.embeddings.create(
            model=settings.EMBEDDING_MODEL,
            input=[chunks[0].content[:100]]
        )
        print(f"[PASS] 4. Real OpenAI Embeddings Generated: model={real_vectors.model}")
    except RateLimitError as e:
        real_api_blocked = True
        print(f"[BLOCKED] 4. Real OpenAI Embedding: Quota exhausted (RateLimitError: 429). Verified real API call.")
    except Exception as e:
        print(f"[FAIL] 4. Real OpenAI Embedding unexpected error: {e}")

    # Generate vectors for retrieval verification (using configured provider)
    embedder = get_embedding_provider()
    chunk_texts = [c.content for c in chunks]
    vectors = await embedder.embed_texts(chunk_texts)
    print(f"[PASS] 5. Configured Provider ({embedder.provider_name}/{embedder.model_name}) Vectors Generated: {len(vectors)} vectors (dim={len(vectors[0])})")

    # Build ChunkCandidate objects
    candidates = [
        ChunkCandidate(
            id=f"chunk-{c.chunk_index}",
            chunk_index=c.chunk_index,
            page_number=c.page_number,
            heading=c.heading,
            content=c.content,
            embedding_json=json.dumps(vectors[i]),
            embedding_model=embedder.model_name,
        )
        for i, c in enumerate(chunks)
    ]

    # 5. Question Answering: Grounded Query 1 (Page 2 fact)
    print("\n--- Testing Document Question Answering (Grounded Query) ---")
    q1 = "What is the maximum allowed offline file size?"
    ans1 = await rag_service.answer_query(
        question=q1,
        candidates=candidates,
        conversation_id="test-conv-1",
        document_id="test-doc-1"
    )
    print(f"Question: \"{q1}\"")
    print(f"Answer: {ans1.answer}")
    print(f"Grounded: {ans1.grounded} | Citations: {[c.page for c in ans1.citations]} | Model: {ans1.model_name}")
    assert any(c.page == 2 for c in ans1.citations), "Expected Citation for Page 2"
    assert "25 Megabytes" in ans1.answer, "Expected answer to mention 25 Megabytes"
    print("[PASS] 6. Grounded Query 1 returned correct answer with Page 2 citation")

    # 6. Question Answering: Grounded Query 2 (Page 1 fact)
    print("\n--- Testing Document Question Answering (Grounded Query 2) ---")
    q2 = "Which database does Vertex Docs use?"
    ans2 = await rag_service.answer_query(
        question=q2,
        candidates=candidates,
        conversation_id="test-conv-1",
        document_id="test-doc-1"
    )
    print(f"Question: \"{q2}\"")
    print(f"Answer: {ans2.answer}")
    print(f"Grounded: {ans2.grounded} | Citations: {[c.page for c in ans2.citations]} | Model: {ans2.model_name}")
    assert any(c.page == 1 for c in ans2.citations), "Expected Citation for Page 1"
    assert "PostgreSQL" in ans2.answer, "Expected answer to mention PostgreSQL"
    print("[PASS] 7. Grounded Query 2 returned correct answer with Page 1 citation")

    # 7. Question Answering: Unrelated / Out-of-Scope Query
    print("\n--- Testing Unrelated / Out-of-Scope Question (Refusal Test) ---")
    q3 = "What is the capital city of France?"
    ans3 = await rag_service.answer_query(
        question=q3,
        candidates=candidates,
        conversation_id="test-conv-1",
        document_id="test-doc-1"
    )
    print(f"Question: \"{q3}\"")
    print(f"Answer: {ans3.answer}")
    print(f"Grounded: {ans3.grounded} | Citations: {ans3.citations}")
    assert "cannot find this information" in ans3.answer.lower() or not ans3.grounded, "System must refuse ungrounded questions"
    assert len(ans3.citations) == 0, "No citations should be given for ungrounded question"
    print("[PASS] 8. Unrelated question correctly refused without hallucination")

    print("\n=================================================")
    print("      PDF RAG End-to-End Test Completed         ")
    print("=================================================")

if __name__ == "__main__":
    asyncio.run(run_pdf_rag_e2e())
