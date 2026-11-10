import secrets
from typing import Optional
from fastapi import Header, HTTPException, status
from app.config import settings


async def verify_internal_secret(
    x_internal_secret: Optional[str] = Header(None, alias="X-Internal-Secret"),
    x_user_id: Optional[str] = Header(None, alias="X-User-Id"),
) -> str:
    """
    Authenticates requests originating strictly from the Node.js API Gateway.
    Uses constant-time comparison to protect against timing attacks.
    """
    if not x_internal_secret:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Missing internal service secret header.",
        )

    is_valid = secrets.compare_digest(
        x_internal_secret.encode("utf-8"),
        settings.INTERNAL_SERVICE_SECRET.encode("utf-8"),
    )

    if not is_valid:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid internal service secret. Access denied.",
        )

    if not x_user_id or not x_user_id.strip():
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="X-User-Id header is required for tenant isolation.",
        )

    return x_user_id.strip()

