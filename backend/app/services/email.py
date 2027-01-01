"""Verification email delivery (QQ SMTP over SSL by default, console mode for dev)."""
from __future__ import annotations

import logging
from email.message import EmailMessage
from email.utils import formataddr

import aiosmtplib

from app.core.config import settings

logger = logging.getLogger("cansays.email")


class EmailDeliveryError(RuntimeError):
    pass


_PURPOSE_TEXT: dict[str, dict[str, str]] = {
    "en": {
        "subject": "Your Cansays verification code",
        "title": "Verify your email",
        "register": "Use this code to create your Cansays account.",
        "login": "Use this code to sign in to Cansays.",
        "reset": "Use this code to reset your Cansays password.",
        "ignore": "If you did not request this, you can safely ignore this email.",
    },
    "zh-CN": {
        "subject": "Cansays 邮箱验证码",
        "title": "验证您的邮箱",
        "register": "使用以下验证码注册 Cansays 账号。",
        "login": "使用以下验证码登录 Cansays。",
        "reset": "使用以下验证码重置您的 Cansays 密码。",
        "ignore": "如果不是您本人操作，请忽略此邮件。",
    },
    "zh-TW": {
        "subject": "Cansays 電子郵件驗證碼",
        "title": "驗證您的電子郵件",
        "register": "使用以下驗證碼註冊 Cansays 帳號。",
        "login": "使用以下驗證碼登入 Cansays。",
        "reset": "使用以下驗證碼重設您的 Cansays 密碼。",
        "ignore": "如果不是您本人操作，請忽略此郵件。",
    },
    "ja": {
        "subject": "Cansays 認証コード",
        "title": "メールアドレスの確認",
        "register": "このコードで Cansays アカウントを作成してください。",
        "login": "このコードで Cansays にログインしてください。",
        "reset": "このコードで Cansays のパスワードを再設定してください。",
        "ignore": "お心当たりがない場合は、このメールを無視してください。",
    },
    "ko": {
        "subject": "Cansays 인증 코드",
        "title": "이메일 인증",
        "register": "아래 코드로 Cansays 계정을 만드세요.",
        "login": "아래 코드로 Cansays에 로그인하세요.",
        "reset": "아래 코드로 Cansays 비밀번호를 재설정하세요.",
        "ignore": "본인이 요청하지 않았다면 이 메일을 무시하세요.",
    },
    "fr": {
        "subject": "Votre code de vérification Cansays",
        "title": "Vérifiez votre adresse e-mail",
        "register": "Utilisez ce code pour créer votre compte Cansays.",
        "login": "Utilisez ce code pour vous connecter à Cansays.",
        "reset": "Utilisez ce code pour réinitialiser votre mot de passe Cansays.",
        "ignore": "Si vous n'êtes pas à l'origine de cette demande, ignorez cet e-mail.",
    },
    "de": {
        "subject": "Dein Cansays Bestätigungscode",
        "title": "E-Mail-Adresse bestätigen",
        "register": "Mit diesem Code erstellst du dein Cansays-Konto.",
        "login": "Mit diesem Code meldest du dich bei Cansays an.",
        "reset": "Mit diesem Code setzt du dein Cansays-Passwort zurück.",
        "ignore": "Falls du dies nicht angefordert hast, ignoriere diese E-Mail.",
    },
    "es": {
        "subject": "Tu código de verificación de Cansays",
        "title": "Verifica tu correo electrónico",
        "register": "Usa este código para crear tu cuenta de Cansays.",
        "login": "Usa este código para iniciar sesión en Cansays.",
        "reset": "Usa este código para restablecer tu contraseña de Cansays.",
        "ignore": "Si no solicitaste este código, ignora este correo.",
    },
    "hi": {
        "subject": "आपका Cansays सत्यापन कोड",
        "title": "अपना ईमेल सत्यापित करें",
        "register": "इस कोड से अपना Cansays खाता बनाएं।",
        "login": "इस कोड से Cansays में साइन इन करें।",
        "reset": "इस कोड से अपना Cansays पासवर्ड रीसेट करें।",
        "ignore": "यदि आपने यह अनुरोध नहीं किया है, तो इस ईमेल को अनदेखा करें।",
    },
}


def _texts(locale: str | None) -> dict[str, str]:
    if not locale:
        return _PURPOSE_TEXT["en"]
    normalized = locale.replace("_", "-")
    if normalized in _PURPOSE_TEXT:
        return _PURPOSE_TEXT[normalized]
    if normalized.lower().startswith("zh"):
        return _PURPOSE_TEXT["zh-CN"] if normalized.lower() in ("zh", "zh-cn", "zh-hans") else _PURPOSE_TEXT["zh-TW"]
    prefix = normalized.split("-")[0].lower()
    return _PURPOSE_TEXT.get(prefix, _PURPOSE_TEXT["en"])


def build_verification_email(
    to_email: str, code: str, purpose: str, locale: str | None, expire_minutes: int
) -> EmailMessage:
    t = _texts(locale)
    intro = t.get(purpose, t["register"])
    message = EmailMessage()
    message["Subject"] = f"{t['subject']} · {code}"
    message["From"] = formataddr((settings.from_name, settings.from_email))
    message["To"] = to_email
    message.set_content(
        f"{t['title']}\n\n{intro}\n\n{code}\n\n"
        f"({expire_minutes} min)\n\n{t['ignore']}\n\n— Cansays"
    )
    html = f"""\
<!doctype html>
<html>
  <body style="margin:0;padding:0;background:#f4f6fb;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,'Helvetica Neue',Arial,'PingFang SC','Microsoft YaHei',sans-serif;">
    <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background:#f4f6fb;padding:36px 12px;">
      <tr>
        <td align="center">
          <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="max-width:520px;background:#ffffff;border-radius:22px;overflow:hidden;box-shadow:0 18px 50px rgba(24,32,72,0.12);">
            <tr>
              <td style="background:linear-gradient(135deg,#4f46e5 0%,#7c3aed 48%,#06b6d4 100%);padding:30px 34px;">
                <div style="color:#ffffff;font-size:26px;font-weight:800;letter-spacing:-0.5px;">Cansays</div>
                <div style="color:rgba(255,255,255,0.82);font-size:13px;margin-top:6px;letter-spacing:0.4px;">FIND IT · STREAM IT</div>
              </td>
            </tr>
            <tr>
              <td style="padding:34px;">
                <h1 style="margin:0 0 10px;color:#111631;font-size:22px;font-weight:800;">{t['title']}</h1>
                <p style="margin:0 0 24px;color:#5d647a;font-size:15px;line-height:1.65;">{intro}</p>
                <div style="background:#f5f5ff;border:1px solid #e3e1ff;border-radius:16px;padding:20px;text-align:center;">
                  <div style="font-family:'SFMono-Regular',Consolas,'Liberation Mono',Menlo,monospace;font-size:36px;line-height:1;font-weight:800;letter-spacing:10px;color:#4338ca;padding-left:10px;">{code}</div>
                </div>
                <p style="margin:18px 0 0;color:#8a90a6;font-size:13px;line-height:1.6;">{expire_minutes} min · {t['ignore']}</p>
              </td>
            </tr>
            <tr>
              <td style="padding:18px 34px;border-top:1px solid #eef0f7;color:#9aa0b4;font-size:12px;">
                © Cansays · This is an automated message, please do not reply.
              </td>
            </tr>
          </table>
        </td>
      </tr>
    </table>
  </body>
</html>"""
    message.add_alternative(html, subtype="html")
    return message


async def send_verification_email(
    to_email: str, code: str, purpose: str, locale: str | None, expire_minutes: int
) -> str:
    """Deliver the code. Returns the delivery channel used: smtp | console."""
    if settings.email_delivery_mode == "console":
        logger.warning(
            "[console-email] verification code for %s (%s): %s", to_email, purpose, code
        )
        return "console"

    message = build_verification_email(to_email, code, purpose, locale, expire_minutes)
    try:
        await aiosmtplib.send(
            message,
            hostname=settings.smtp_server,
            port=settings.smtp_port,
            username=settings.smtp_username or None,
            password=settings.smtp_password or None,
            use_tls=settings.smtp_ssl,
            start_tls=settings.smtp_tls and not settings.smtp_ssl,
            timeout=settings.smtp_timeout_seconds,
        )
    except Exception as exc:  # network / auth errors from aiosmtplib
        logger.error("Failed to send verification email to %s: %s", to_email, exc)
        raise EmailDeliveryError(str(exc)) from exc
    return "smtp"
