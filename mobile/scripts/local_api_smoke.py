"""Run real TCP HTTP checks against a disposable DevGuard backend, never production."""
import argparse
import base64
import hashlib
import hmac
import json
import os
from pathlib import Path
import secrets
import socket
import subprocess
import sys
import tempfile
import time
from urllib.error import HTTPError
from urllib.request import build_opener, ProxyHandler, Request
import zipfile

MOBILE = Path(__file__).resolve().parents[1]


def fixture_totp(secret):
    key = base64.b32decode(secret)
    step = int(time.time()) // 30
    mac = hmac.digest(key, step.to_bytes(8, "big"), hashlib.sha1)
    offset = mac[-1] & 15
    number = int.from_bytes(mac[offset:offset + 4], "big") & 0x7fffffff
    return f"{number % 1000000:06d}"


def smoke(origin, archive):
    opener = build_opener(ProxyHandler({}))

    def request(path, *, method="GET", token=None, data=None, raw=None, status=200):
        headers = {"Accept": "application/json", "Cache-Control": "no-store"}
        if token:
            headers["Authorization"] = f"Bearer {token}"
        body = raw if raw is not None else json.dumps(data).encode() if data is not None else None
        if raw is not None:
            headers["Content-Type"] = "application/zip"
        elif data is not None:
            headers["Content-Type"] = "application/json"
        try:
            response = opener.open(Request(f"{origin}/api/v1{path}", body, headers, method=method), timeout=12)
        except HTTPError as error:
            response = error
        with response:
            if response.status != status:
                raise AssertionError(f"{method} {path}: expected {status}, received {response.status}")
            body = response.read(16 * 1024 * 1024 + 1)
            assert len(body) <= 16 * 1024 * 1024
            if path.endswith("/pdf") and status == 200:
                assert response.headers.get_content_type() == "application/pdf"
                assert body.startswith(b"%PDF-") and b"%%EOF" in body[-1024:]
                return body
            return json.loads(body) if body else {}

    def account(label):
        slug = label.lower().replace(" ", "-")
        email = f"{slug}-{secrets.token_hex(8)}@example.org"
        password = "Az7!" + secrets.token_urlsafe(24)
        credentials = {"email": email, "password": password}
        request("/auth/register", method="POST", data={"name": label, **credentials}, status=201)
        token = request("/auth/login", method="POST", data=credentials)["access_token"]
        assert request("/auth/me", token=token)["email"] == email
        return credentials, token

    assert request("/health") == {"status": "ok"}
    request("/auth/me", status=401)
    owner, token = account("Smoke owner")
    _, other = account("Smoke other")
    config = request("/billing/configuration", token=token)
    assert config["provider"] == "unconfigured" and config["checkout_enabled"] is False
    assert request("/billing/history", token=token)["payments"] == []
    item = request("/assessments/zip?filename=fixture.zip", method="POST", token=token, raw=archive.read_bytes(), status=202)
    identifier = item["id"]
    path = f"/assessments/{identifier}"
    deadline = time.monotonic() + 30
    while time.monotonic() < deadline:
        item = request(path, token=token)
        if item["status"] in {"completed", "failed"}:
            break
        time.sleep(0.4)
    assert item["status"] == "completed", "Worker did not complete the synthetic archive"
    assert item["results"]["languages"]["Python"] == 1
    request(path + "/pdf", token=token)
    assert request("/assessments/overview", token=token)["total"] == 1
    assert request("/assessments?kind=zip&status=completed", token=token)["items"][0]["id"] == identifier
    request(path, token=other, status=404)
    request(path + "/pdf", token=other, status=404)
    assert request("/assessments/overview", token=other)["total"] == 0
    replacement = "Az7!" + secrets.token_urlsafe(24)
    request("/auth/password", method="POST", token=token, data={"current_password": owner["password"], "new_password": replacement}, status=204)
    request("/auth/me", token=token, status=401)
    request("/auth/login", method="POST", data=owner, status=401)
    token = request("/auth/login", method="POST", data={**owner, "password": replacement})["access_token"]
    request("/auth/native/logout-all", method="POST", token=token, status=204)
    request("/auth/me", token=token, status=401)
    assert request("/auth/me", token=other)
    token = request("/auth/login", method="POST", data={**owner, "password": replacement})["access_token"]
    assert request("/auth/closure-request", token=token)["status"] == "none"
    assert request("/auth/closure-request", method="POST", token=token,
                   data={"current_password": replacement, "confirmation": "REQUEST"})["status"] == "pending"
    assert request("/auth/closure-request", method="POST", token=token,
                   data={"current_password": replacement, "confirmation": "WITHDRAW"})["status"] == "withdrawn"
    assert request("/auth/closure-request", token=other)["status"] == "none"
    request("/auth/password/recovery/start", method="POST", data={"email":owner["email"]}, status=503)
    request("/auth/delete-account", method="POST", token=token,
            data={"current_password": replacement, "confirmation": "DELETE"}, status=204)
    request("/auth/me", token=token, status=401)
    request("/auth/login", method="POST", data={**owner, "password": replacement}, status=401)
    assert request("/auth/me", token=other)
    credentials, mfa_token = account("MFA fixture")
    identity = request("/auth/identity", token=mfa_token)
    assert not identity["email_verified"] and identity["mfa_enrollment_available"]
    request("/auth/email/start", method="POST", token=mfa_token, data={}, status=503)
    setup = request("/auth/mfa/start", method="POST", token=mfa_token,
                    data={"current_password":credentials["password"]})
    code = fixture_totp(setup["secret"])
    backup = request("/auth/mfa/confirm", method="POST", token=mfa_token,
                     data={"current_password":credentials["password"], "code":code})["backup_codes"]
    assert len(backup) == 8 and len(set(backup)) == 8
    request("/auth/me", token=mfa_token, status=401)
    request("/auth/login", method="POST", data=credentials, status=428)
    request("/auth/login", method="POST", data={**credentials,"mfa_code":code}, status=401)
    mfa_token = request("/auth/login", method="POST", data={**credentials,"mfa_code":backup[0]})["access_token"]
    assert request("/auth/identity", token=mfa_token)["backup_codes_remaining"] == 7
    request("/auth/login", method="POST", data={**credentials,"mfa_code":backup[0]}, status=401)
    print("PASS: MFA provisioning, session revocation, TOTP replay rejection, backup code consumption and disabled email delivery.", flush=True)
    print("PASS: real HTTP health, registration, login, authorization, ZIP worker, PDF, history, billing disabled, password change, revocation, reviewed closure, disabled recovery and eligible account deletion.", flush=True)
    return {"DEVGUARD_CONTRACT_MFA_EMAIL": credentials["email"], "DEVGUARD_CONTRACT_MFA_PASSWORD": credentials["password"],
            "DEVGUARD_CONTRACT_MFA_CODE": backup[1], "DEVGUARD_CONTRACT_MFA_DISABLE": backup[2]}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--backend", type=Path, required=True)
    parser.add_argument("--python", type=Path, default=Path(sys.executable))
    parser.add_argument("--flutter", action="store_true", help="Also run the Dart client contract test")
    args = parser.parse_args()
    backend = args.backend.resolve()
    python = str(args.python.absolute())
    if not (backend / "app" / "main.py").is_file():
        raise SystemExit("Expected DevGuard backend source")
    with tempfile.TemporaryDirectory(prefix="devguard-contract-") as directory:
        temp = Path(directory)
        # A unique loopback listener, temporary DB, generated secret and explicitly
        # disabled billing/reputation. No production URL or supplied credentials.
        with socket.socket() as listener:
            listener.bind(("127.0.0.1", 0))
            port = listener.getsockname()[1]
        origin = f"http://127.0.0.1:{port}"
        env = {key: value for key, value in os.environ.items()
               if not key.startswith(("STRIPE_", "SAFEPAY_", "SHIELD_", "RECOVERY_", "DEVGUARD_MFA_"))}
        env.update(DATABASE_URL=f"sqlite:///{temp / 'contract.db'}",
                   DEVGUARD_ENV="test", JWT_SECRET=secrets.token_urlsafe(48), PUBLIC_ORIGIN=origin,
                   BILLING_PROVIDER="unconfigured", WEB_RISK_API_KEY="", SAFEPAY_LIVE_ENABLED="false",
                   DEVGUARD_ACCOUNT_DELETION_ENABLED="true", DEVGUARD_CLOSURE_REQUESTS_ENABLED="true",
                   DEVGUARD_RECOVERY_ENABLED="false", DEVGUARD_EMAIL_VERIFICATION_ENABLED="false",
                   DEVGUARD_MFA_ENROLLMENT_ENABLED="true",
                   DEVGUARD_MFA_KEY=base64.urlsafe_b64encode(secrets.token_bytes(32)).decode())
        subprocess.run([python, "-c", "from app.db import Base, engine; Base.metadata.create_all(engine)"],
                       cwd=backend, env=env, check=True, timeout=60)
        archive = temp / "fixture.zip"
        with zipfile.ZipFile(archive, "w") as fixture:
            fixture.writestr("sample/main.py", "def greeting():\n    return 'hello'\n")
        with (temp / "server.log").open("w+") as log:
            server = subprocess.Popen([python, "-m", "uvicorn", "app.main:app",
                                       "--host", "127.0.0.1", "--port", str(port), "--no-access-log"],
                                      cwd=backend, env=env, stdout=log, stderr=subprocess.STDOUT)
            try:
                opener = build_opener(ProxyHandler({}))
                until = time.monotonic() + 60
                while time.monotonic() < until:
                    if server.poll() is not None:
                        raise RuntimeError("Local server stopped during initialization")
                    try:
                        with opener.open(origin + "/api/v1/health", timeout=2) as response:
                            if response.status == 200 and json.load(response) == {"status": "ok"}:
                                break
                    except OSError:
                        time.sleep(0.25)
                else:
                    raise RuntimeError("Local backend never became ready")
                mfa_fixture = smoke(origin, archive)
                if args.flutter:
                    client_env = {**os.environ, **mfa_fixture, "DEVGUARD_CONTRACT_PORT": str(port),
                                  "DEVGUARD_CONTRACT_ARCHIVE": str(archive)}
                    subprocess.run(["flutter", "test", "--reporter", "expanded",
                                    "contract_test/backend_contract_test.dart"], cwd=MOBILE,
                                   env=client_env, check=True, timeout=240)
            finally:
                server.terminate()
                try:
                    server.wait(timeout=10)
                except subprocess.TimeoutExpired:
                    server.kill()
                    server.wait()


if __name__ == "__main__":
    main()
