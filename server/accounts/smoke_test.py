"""Smoke test for the accounts API. Usage: python3 smoke_test.py <base_url>
Creates a random throwaway account and prints only pass/fail lines (no secrets)."""
import json
import secrets
import sys
import urllib.error
import urllib.request

BASE = sys.argv[1].rstrip("/") if len(sys.argv) > 1 else "http://127.0.0.1:8710"


def call(method, path, body=None, token=None, raw=None):
    data = raw if raw is not None else (json.dumps(body).encode() if body is not None else None)
    req = urllib.request.Request(BASE + path, data=data, method=method)
    req.add_header("Content-Type", "application/json")
    if token:
        req.add_header("Authorization", "Bearer " + token)
    try:
        with urllib.request.urlopen(req, timeout=10) as r:
            txt = r.read().decode()
            return r.status, (json.loads(txt) if txt else None)
    except urllib.error.HTTPError as e:
        txt = e.read().decode()
        try:
            return e.code, json.loads(txt)
        except ValueError:
            return e.code, txt


fails = 0


def check(name, cond):
    global fails
    print(("PASS " if cond else "FAIL ") + name)
    fails += 0 if cond else 1


tag = secrets.token_hex(3)
email, user, pw = f"smoke_{tag}@example.com", f"smoke{tag}", secrets.token_urlsafe(9)[:12]
check("health", call("GET", "/health")[0] == 200)
s, b = call("POST", "/accounts", {"email": email, "username": user, "password": pw})
check("create 201", s == 201)
s, b = call("POST", "/accounts", {"email": "x" + email, "username": user.upper(), "password": pw})
check("duplicate username 409", s == 409 and b.get("error") == "username_exists")
s, b = call("POST", "/accounts", {"email": email.upper(), "username": user + "x", "password": pw})
check("duplicate email 409", s == 409 and b.get("error") == "email_exists")
check("underscore username 400", call("POST", "/accounts", {"email": "u" + email, "username": "a_b_c", "password": pw})[1].get("error") == "invalid_username")
check("short username 400", call("POST", "/accounts", {"email": "a" + email, "username": "ab", "password": pw})[1].get("error") == "username_too_short")
check("long password 400", call("POST", "/accounts", {"email": "a" + email, "username": user + "y", "password": "x" * 21})[1].get("error") == "password_too_long")
s, b = call("POST", "/login", {"email": email, "password": pw + "!"})
check("wrong password 401", s == 401 and b.get("error") == "bad_credentials")
s, b = call("POST", "/login", {"email": email, "password": pw, "ttl": 3600})
check("login 200", s == 200 and b.get("username") == user and b.get("expires_at", 0) > 0)
tok = b.get("token") if isinstance(b, dict) else None
check("get save before put 404", call("GET", "/saves/main", token=tok)[0] == 404)
doc = {"v": 1, "blob": '{"level": 3, "cash": 120}'}
check("put save 204", call("PUT", "/saves/main", doc, token=tok)[0] == 204)
s, b = call("GET", "/saves/main", token=tok)
check("get save round-trip", s == 200 and b == doc)
check("no token 401", call("GET", "/saves/main")[0] == 401)
check("bad token 401", call("GET", "/saves/main", token="nope")[0] == 401)
check("oversize 413", call("PUT", "/saves/main", raw=b'{"a":"' + b"x" * (1024 * 1024 + 10) + b'"}', token=tok)[0] == 413)
check("logout 204", call("POST", "/logout", token=tok)[0] == 204)
check("token dead after logout", call("GET", "/saves/main", token=tok)[0] == 401)
print("SMOKE_USER", user)
sys.exit(1 if fails else 0)
