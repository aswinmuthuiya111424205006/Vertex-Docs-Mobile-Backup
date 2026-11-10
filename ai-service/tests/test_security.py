import pytest
from fastapi.testclient import TestClient
from app.main import app
from app.config import settings

client = TestClient(app)


def test_missing_internal_secret_rejected():
    response = client.post(
        "/rag/query",
        headers={"X-User-Id": "user-123"},
        json={"conversation_id": "c1", "document_id": "d1", "question": "What is this?"},
    )
    assert response.status_code == 401
    assert "Missing internal service secret" in response.text or "Not authenticated" in response.text or "detail" in response.json()


def test_invalid_internal_secret_rejected():
    response = client.post(
        "/rag/query",
        headers={"X-Internal-Secret": "wrong-secret", "X-User-Id": "user-123"},
        json={"conversation_id": "c1", "document_id": "d1", "question": "What is this?"},
    )
    assert response.status_code == 401
    assert "Invalid internal service secret" in response.json()["detail"]


def test_missing_user_id_rejected():
    response = client.post(
        "/rag/query",
        headers={"X-Internal-Secret": settings.INTERNAL_SERVICE_SECRET},
        json={"conversation_id": "c1", "document_id": "d1", "question": "What is this?"},
    )
    assert response.status_code == 400
    assert "X-User-Id header is required" in response.json()["detail"]



def test_empty_user_id_rejected():
    response = client.post(
        "/rag/query",
        headers={"X-Internal-Secret": settings.INTERNAL_SERVICE_SECRET, "X-User-Id": "   "},
        json={"conversation_id": "c1", "document_id": "d1", "question": "What is this?"},
    )
    assert response.status_code == 400
    assert "X-User-Id header is required" in response.json()["detail"]
