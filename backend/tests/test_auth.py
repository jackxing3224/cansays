from __future__ import annotations

API = "/api/v1"


def _send_code(client, email: str, purpose: str = "register") -> dict:
    response = client.post(f"{API}/auth/send-code", json={"email": email, "purpose": purpose, "locale": "en"})
    assert response.status_code == 200, response.text
    return response.json()


def _register(client, email: str, password: str = "Passw0rd!23", nickname: str = "Tester") -> dict:
    code = _send_code(client, email, "register")["dev_code"]
    response = client.post(
        f"{API}/auth/register",
        json={"email": email, "code": code, "password": password, "nickname": nickname, "locale": "zh-CN"},
    )
    assert response.status_code == 201, response.text
    return response.json()


def test_register_login_and_profile(client):
    email = "alice@example.com"
    sent = _send_code(client, email, "register")
    assert sent["delivery"] == "console"
    assert len(sent["dev_code"]) == 6

    # weak password is rejected without consuming the code
    weak = client.post(
        f"{API}/auth/register",
        json={"email": email, "code": sent["dev_code"], "password": "short"},
    )
    assert weak.status_code == 400 and weak.json()["error"]["code"] == "WEAK_PASSWORD"

    # wrong code
    wrong = client.post(
        f"{API}/auth/register",
        json={"email": email, "code": "000000", "password": "Passw0rd!23"},
    )
    assert wrong.status_code == 400 and wrong.json()["error"]["code"] == "CODE_INCORRECT"

    registered = client.post(
        f"{API}/auth/register",
        json={
            "email": email,
            "code": sent["dev_code"],
            "password": "Passw0rd!23",
            "nickname": "Alice",
            "locale": "zh-CN",
        },
    )
    assert registered.status_code == 201, registered.text
    data = registered.json()
    assert data["token_type"] == "bearer"
    assert data["user"]["email"] == email
    assert data["user"]["nickname"] == "Alice"
    assert data["user"]["email_verified"] is True
    token = data["access_token"]

    # duplicate registration blocked
    again = client.post(f"{API}/auth/send-code", json={"email": email, "purpose": "register"})
    assert again.status_code == 409 and again.json()["error"]["code"] == "EMAIL_ALREADY_REGISTERED"

    # password login
    login = client.post(f"{API}/auth/login", json={"email": email.upper(), "password": "Passw0rd!23"})
    assert login.status_code == 200, login.text
    assert login.json()["user"]["email"] == email
    bad_login = client.post(f"{API}/auth/login", json={"email": email, "password": "WrongPass1"})
    assert bad_login.status_code == 401 and bad_login.json()["error"]["code"] == "INVALID_CREDENTIALS"

    # authenticated profile
    headers = {"Authorization": f"Bearer {token}"}
    me = client.get(f"{API}/auth/me", headers=headers)
    assert me.status_code == 200
    assert me.json()["user"]["email"] == email
    assert me.json()["favorite_count"] == 0

    updated = client.patch(f"{API}/auth/me", headers=headers, json={"nickname": "Alice W.", "locale": "ja"})
    assert updated.status_code == 200 and updated.json()["nickname"] == "Alice W." and updated.json()["locale"] == "ja"

    invalid_locale = client.patch(f"{API}/auth/me", headers=headers, json={"locale": "xx"})
    assert invalid_locale.status_code == 400 and invalid_locale.json()["error"]["code"] == "INVALID_LOCALE"

    # change password
    changed = client.post(
        f"{API}/auth/change-password",
        headers=headers,
        json={"current_password": "Passw0rd!23", "new_password": "NewPassw0rd!45"},
    )
    assert changed.status_code == 200
    assert client.post(f"{API}/auth/login", json={"email": email, "password": "Passw0rd!23"}).status_code == 401
    assert client.post(f"{API}/auth/login", json={"email": email, "password": "NewPassw0rd!45"}).status_code == 200

    # unauthorized without token
    assert client.get(f"{API}/auth/me").status_code == 401


def test_send_code_rate_limit_and_login_with_code(client):
    email = "bob@example.com"
    first = _send_code(client, email, "register")
    too_fast = client.post(f"{API}/auth/send-code", json={"email": email, "purpose": "register"})
    assert too_fast.status_code == 429
    body = too_fast.json()["error"]
    assert body["code"] == "CODE_TOO_FREQUENT" and body["retry_after"] > 0

    registered = client.post(
        f"{API}/auth/register",
        json={"email": email, "code": first["dev_code"], "password": "Passw0rd!23"},
    )
    assert registered.status_code == 201

    # passwordless login uses a separate purpose bucket, so no resend cooldown
    login_code = _send_code(client, email, "login")["dev_code"]
    login = client.post(f"{API}/auth/login-code", json={"email": email, "code": login_code})
    assert login.status_code == 200, login.text
    assert login.json()["access_token"]

    # used code cannot be replayed
    replay = client.post(f"{API}/auth/login-code", json={"email": email, "code": login_code})
    assert replay.status_code == 400 and replay.json()["error"]["code"] == "CODE_INVALID"

    missing = client.post(f"{API}/auth/send-code", json={"email": "nobody@example.com", "purpose": "login"})
    assert missing.status_code == 404 and missing.json()["error"]["code"] == "ACCOUNT_NOT_FOUND"


def test_password_reset_flow(client):
    email = "carol@example.com"
    _register(client, email, "OldPassw0rd!1")
    code = _send_code(client, email, "reset")["dev_code"]
    reset = client.post(
        f"{API}/auth/reset-password",
        json={"email": email, "code": code, "new_password": "ResetPassw0rd!9"},
    )
    assert reset.status_code == 200
    assert client.post(f"{API}/auth/login", json={"email": email, "password": "OldPassw0rd!1"}).status_code == 401
    assert client.post(f"{API}/auth/login", json={"email": email, "password": "ResetPassw0rd!9"}).status_code == 200


def test_validation_errors_have_stable_shape(client):
    response = client.post(f"{API}/auth/send-code", json={"email": "not-an-email", "purpose": "register"})
    assert response.status_code == 422
    error = response.json()["error"]
    assert error["code"] == "VALIDATION_ERROR"
    assert error["fields"]
