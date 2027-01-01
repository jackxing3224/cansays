"""Authentication: email verification codes, registration, login, profile."""
from __future__ import annotations

import logging
from datetime import timedelta

from fastapi import APIRouter, Depends, Request
from sqlalchemy import func, select, update
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app.core.config import settings
from app.core.database import get_db
from app.core.deps import get_client_ip, get_current_user
from app.core.errors import APIError
from app.core.security import (
    create_access_token,
    generate_verification_code,
    hash_password,
    hash_verification_code,
    normalize_email,
    validate_password_strength,
    verify_password,
    verify_verification_code,
)
from app.core.timeutil import utcnow
from app.models.torrent import Favorite, UserHistory
from app.models.user import EmailVerification, User
from app.schemas.auth import (
    ChangePasswordRequest,
    LoginCodeRequest,
    LoginRequest,
    RegisterRequest,
    ResetPasswordRequest,
    SendCodeRequest,
    SendCodeResponse,
    TokenResponse,
    UpdateProfileRequest,
    UserOut,
)
from app.schemas.common import MessageResponse
from app.schemas.torrent import MeResponse
from app.services.email import EmailDeliveryError, send_verification_email

logger = logging.getLogger("cansays.auth")
router = APIRouter(prefix="/auth", tags=["auth"])

SUPPORTED_LOCALES = {"en", "zh-CN", "zh-TW", "fr", "de", "hi", "ja", "ko", "es"}


# --------------------------------------------------------------------- helpers
def _issue_token(user: User) -> TokenResponse:
    token, expires_in = create_access_token(user.id)
    return TokenResponse(access_token=token, expires_in=expires_in, user=UserOut.model_validate(user))


def _validate_password(password: str) -> None:
    problem = validate_password_strength(password)
    if problem:
        raise APIError(400, "WEAK_PASSWORD", problem, extra={"reason": problem})


def _consume_code(db: Session, email: str, purpose: str, code: str) -> EmailVerification:
    """Validate and consume the newest unused verification code for email+purpose."""
    now = utcnow()
    record = db.scalars(
        select(EmailVerification)
        .where(
            EmailVerification.email == email,
            EmailVerification.purpose == purpose,
            EmailVerification.used_at.is_(None),
        )
        .order_by(EmailVerification.created_at.desc(), EmailVerification.id.desc())
        .limit(1)
    ).first()
    if record is None:
        raise APIError(400, "CODE_INVALID", "Verification code is invalid or has already been used")
    if record.expires_at < now:
        record.used_at = now
        db.commit()
        raise APIError(400, "CODE_EXPIRED", "Verification code has expired, please request a new one")
    if record.attempts >= settings.verification_max_attempts:
        raise APIError(400, "CODE_TOO_MANY_ATTEMPTS", "Too many attempts, please request a new code")
    if not verify_verification_code(email, purpose, code, record.code_hash):
        record.attempts += 1
        db.commit()
        remaining = max(0, settings.verification_max_attempts - record.attempts)
        raise APIError(
            400,
            "CODE_INCORRECT",
            "Verification code is incorrect",
            extra={"attempts_left": remaining},
        )
    record.used_at = now
    return record


def _deliver_code_response(dev_code: str | None, delivery: str) -> SendCodeResponse:
    return SendCodeResponse(
        message="Verification code sent",
        expires_in=settings.verification_code_expire_minutes * 60,
        resend_after=settings.verification_resend_seconds,
        delivery=delivery,
        dev_code=dev_code if delivery == "console" else None,
    )


# ------------------------------------------------------------------ endpoints
@router.post("/send-code", response_model=SendCodeResponse)
async def send_code(payload: SendCodeRequest, request: Request, db: Session = Depends(get_db)):
    email = payload.email
    purpose = payload.purpose
    now = utcnow()

    existing_user = db.scalars(select(User).where(User.email == email)).first()
    if purpose == "register" and existing_user is not None:
        raise APIError(409, "EMAIL_ALREADY_REGISTERED", "This email is already registered")
    if purpose in ("login", "reset") and existing_user is None:
        raise APIError(404, "ACCOUNT_NOT_FOUND", "No account is registered with this email")
    if purpose == "login" and existing_user is not None and not existing_user.is_active:
        raise APIError(403, "ACCOUNT_DISABLED", "This account has been disabled")

    latest = db.scalars(
        select(EmailVerification)
        .where(EmailVerification.email == email, EmailVerification.purpose == purpose)
        .order_by(EmailVerification.created_at.desc(), EmailVerification.id.desc())
        .limit(1)
    ).first()
    if latest is not None:
        elapsed = (now - latest.created_at).total_seconds()
        if elapsed < settings.verification_resend_seconds:
            retry_after = int(settings.verification_resend_seconds - elapsed) + 1
            raise APIError(
                429,
                "CODE_TOO_FREQUENT",
                "Please wait before requesting another code",
                extra={"retry_after": retry_after},
                headers={"Retry-After": str(retry_after)},
            )

    hourly = db.scalar(
        select(func.count(EmailVerification.id)).where(
            EmailVerification.email == email,
            EmailVerification.purpose == purpose,
            EmailVerification.created_at >= now - timedelta(hours=1),
        )
    )
    if (hourly or 0) >= settings.verification_hourly_limit:
        raise APIError(429, "CODE_RATE_LIMITED", "Too many codes requested, please try again later")

    # Invalidate previous unused codes of this purpose.
    db.execute(
        update(EmailVerification)
        .where(
            EmailVerification.email == email,
            EmailVerification.purpose == purpose,
            EmailVerification.used_at.is_(None),
        )
        .values(used_at=now)
    )

    code = generate_verification_code()
    record = EmailVerification(
        email=email,
        purpose=purpose,
        code_hash=hash_verification_code(email, purpose, code),
        expires_at=now + timedelta(minutes=settings.verification_code_expire_minutes),
        request_ip=get_client_ip(request),
        created_at=now,
    )
    db.add(record)
    db.flush()
    try:
        delivery = await send_verification_email(
            email,
            code,
            purpose,
            payload.locale or (existing_user.locale if existing_user else "en"),
            settings.verification_code_expire_minutes,
        )
    except EmailDeliveryError:
        record.used_at = utcnow()
        db.commit()
        raise APIError(
            502,
            "EMAIL_SEND_FAILED",
            "Unable to send the verification email right now, please try again later",
        )
    db.commit()
    return _deliver_code_response(code, delivery)


@router.post("/register", response_model=TokenResponse, status_code=201)
def register(payload: RegisterRequest, db: Session = Depends(get_db)):
    email = payload.email
    existing = db.scalars(select(User).where(User.email == email)).first()
    if existing is not None:
        raise APIError(409, "EMAIL_ALREADY_REGISTERED", "This email is already registered")
    _validate_password(payload.password)

    _consume_code(db, email, "register", payload.code)
    nickname = (payload.nickname or "").strip() or email.split("@")[0][:32]
    locale = payload.locale if payload.locale in SUPPORTED_LOCALES else "en"
    now = utcnow()
    user = User(
        email=email,
        password_hash=hash_password(payload.password),
        nickname=nickname[:40],
        locale=locale,
        email_verified=True,
        is_active=True,
        created_at=now,
        updated_at=now,
        last_login_at=now,
    )
    db.add(user)
    try:
        db.commit()
    except IntegrityError:
        db.rollback()
        raise APIError(409, "EMAIL_ALREADY_REGISTERED", "This email is already registered")
    db.refresh(user)
    logger.info("New user registered: %s", email)
    return _issue_token(user)


@router.post("/login", response_model=TokenResponse)
def login(payload: LoginRequest, db: Session = Depends(get_db)):
    user = db.scalars(select(User).where(User.email == payload.email)).first()
    if user is None or not verify_password(payload.password, user.password_hash):
        raise APIError(401, "INVALID_CREDENTIALS", "Invalid email or password")
    if not user.is_active:
        raise APIError(403, "ACCOUNT_DISABLED", "This account has been disabled")
    user.last_login_at = utcnow()
    db.commit()
    return _issue_token(user)


@router.post("/login-code", response_model=TokenResponse)
def login_with_code(payload: LoginCodeRequest, db: Session = Depends(get_db)):
    user = db.scalars(select(User).where(User.email == payload.email)).first()
    if user is None:
        raise APIError(404, "ACCOUNT_NOT_FOUND", "No account is registered with this email")
    if not user.is_active:
        raise APIError(403, "ACCOUNT_DISABLED", "This account has been disabled")
    _consume_code(db, payload.email, "login", payload.code)
    user.last_login_at = utcnow()
    db.commit()
    return _issue_token(user)


@router.post("/reset-password", response_model=MessageResponse)
def reset_password(payload: ResetPasswordRequest, db: Session = Depends(get_db)):
    user = db.scalars(select(User).where(User.email == payload.email)).first()
    if user is None:
        raise APIError(404, "ACCOUNT_NOT_FOUND", "No account is registered with this email")
    _validate_password(payload.new_password)
    _consume_code(db, payload.email, "reset", payload.code)
    user.password_hash = hash_password(payload.new_password)
    user.updated_at = utcnow()
    db.commit()
    return MessageResponse(message="Password has been reset", code="PASSWORD_RESET")


@router.get("/me", response_model=MeResponse)
def me(user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    favorite_count = db.scalar(select(func.count(Favorite.torrent_id)).where(Favorite.user_id == user.id)) or 0
    history_count = db.scalar(select(func.count(UserHistory.id)).where(UserHistory.user_id == user.id)) or 0
    return MeResponse(user=UserOut.model_validate(user), favorite_count=favorite_count, history_count=history_count)


@router.patch("/me", response_model=UserOut)
def update_me(
    payload: UpdateProfileRequest,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    if payload.nickname is not None:
        user.nickname = payload.nickname.strip()[:40]
    if payload.locale is not None:
        if payload.locale not in SUPPORTED_LOCALES:
            raise APIError(400, "INVALID_LOCALE", "Unsupported language")
        user.locale = payload.locale
    user.updated_at = utcnow()
    db.commit()
    db.refresh(user)
    return UserOut.model_validate(user)


@router.post("/change-password", response_model=MessageResponse)
def change_password(
    payload: ChangePasswordRequest,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    if not verify_password(payload.current_password, user.password_hash):
        raise APIError(400, "INVALID_CURRENT_PASSWORD", "Current password is incorrect")
    _validate_password(payload.new_password)
    user.password_hash = hash_password(payload.new_password)
    user.updated_at = utcnow()
    db.commit()
    return MessageResponse(message="Password updated", code="PASSWORD_UPDATED")


@router.post("/logout", response_model=MessageResponse)
def logout(_: User = Depends(get_current_user)):
    # Stateless JWT: the client discards its token. Endpoint exists for symmetry / auditing.
    return MessageResponse(message="Signed out", code="LOGGED_OUT")
