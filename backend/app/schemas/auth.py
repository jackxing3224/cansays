from __future__ import annotations

import re
from typing import Literal

from pydantic import BaseModel, EmailStr, Field, field_validator

from app.core.security import normalize_email
from app.schemas.common import APIModel, UTCDateTime

CodePurpose = Literal["register", "login", "reset"]


class SendCodeRequest(BaseModel):
    email: EmailStr
    purpose: CodePurpose = "register"
    locale: str | None = Field(default=None, max_length=16)

    @field_validator("email")
    @classmethod
    def _normalize(cls, value: str) -> str:
        return normalize_email(value)


class SendCodeResponse(BaseModel):
    message: str
    code: str = "OK"
    expires_in: int
    resend_after: int
    delivery: str = "smtp"
    # Only populated when EMAIL_DELIVERY_MODE=console (local development).
    dev_code: str | None = None


class RegisterRequest(BaseModel):
    email: EmailStr
    code: str = Field(min_length=6, max_length=6)
    password: str = Field(min_length=1, max_length=128)
    nickname: str | None = Field(default=None, max_length=40)
    locale: str | None = Field(default=None, max_length=16)

    @field_validator("email")
    @classmethod
    def _normalize(cls, value: str) -> str:
        return normalize_email(value)

    @field_validator("code")
    @classmethod
    def _code_digits(cls, value: str) -> str:
        value = value.strip()
        if not re.fullmatch(r"\d{6}", value):
            raise ValueError("Verification code must be 6 digits")
        return value


class LoginRequest(BaseModel):
    email: EmailStr
    password: str = Field(min_length=1, max_length=128)

    @field_validator("email")
    @classmethod
    def _normalize(cls, value: str) -> str:
        return normalize_email(value)


class LoginCodeRequest(BaseModel):
    email: EmailStr
    code: str = Field(min_length=6, max_length=6)

    @field_validator("email")
    @classmethod
    def _normalize(cls, value: str) -> str:
        return normalize_email(value)

    @field_validator("code")
    @classmethod
    def _code_digits(cls, value: str) -> str:
        value = value.strip()
        if not re.fullmatch(r"\d{6}", value):
            raise ValueError("Verification code must be 6 digits")
        return value


class ResetPasswordRequest(BaseModel):
    email: EmailStr
    code: str = Field(min_length=6, max_length=6)
    new_password: str = Field(min_length=1, max_length=128)

    @field_validator("email")
    @classmethod
    def _normalize(cls, value: str) -> str:
        return normalize_email(value)

    @field_validator("new_password")
    @classmethod
    def _new_password_not_empty(cls, value: str) -> str:
        if not value:
            raise ValueError("Password is required")
        return value


class UserOut(APIModel):
    id: int
    email: str
    nickname: str
    locale: str
    email_verified: bool
    created_at: UTCDateTime


class TokenResponse(BaseModel):
    access_token: str
    token_type: str = "bearer"
    expires_in: int
    user: UserOut


class UpdateProfileRequest(BaseModel):
    nickname: str | None = Field(default=None, max_length=40)
    locale: str | None = Field(default=None, max_length=16)

    @field_validator("nickname")
    @classmethod
    def _strip_nickname(cls, value: str | None) -> str | None:
        if value is None:
            return None
        value = value.strip()
        if not value:
            raise ValueError("Nickname cannot be empty")
        return value


class ChangePasswordRequest(BaseModel):
    current_password: str = Field(min_length=1, max_length=128)
    new_password: str = Field(min_length=1, max_length=128)
