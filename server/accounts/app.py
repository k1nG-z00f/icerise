"""IceRise accounts + cloud-save API.

Endpoints (all JSON; errors are {"error": <code>, "message": <text>}):
  POST /accounts      {email, username, password}            -> 201 {username}
  POST /login         {email, password, [ttl]}               -> 200 {token, username, expires_at}
  POST /logout        Authorization: Bearer <token>          -> 204
  GET  /saves/{name}  Authorization: Bearer <token>          -> 200 <document> | 404
  PUT  /saves/{name}  Authorization: Bearer <token>, <JSON>  -> 204
  GET  /health                                              -> 200 {"ok": true}

Storage is one SQLite file. Passwords are hashed with argon2id; session tokens are
random and only their SHA-256 is stored. Runs behind Caddy (TLS) on 127.0.0.1.
"""
from __future__ import annotations

import hashlib
import json
import os
import re
import secrets
import sqlite3
import threading
import time
from collections import defaultdict, deque

from argon2 import PasswordHasher
from argon2.exceptions import InvalidHashError, VerificationError
from fastapi import FastAPI, Request
from fastapi.responses import JSONResponse, Response

DB_PATH = os.environ.get("ACCOUNTS_DB", "/var/lib/icerise-accounts/accounts.db")
MAX_BODY = int(os.environ.get("ACCOUNTS_MAX_BODY", str(1024 * 1024)))  # 1 MiB
DEFAULT_TTL = 7 * 86400
MAX_TTL = 30 * 86400
# Email verification hook: when true, new accounts start unverified and /login
# refuses them with "not_verified" until something sets verified=1
# (see send_verification below).
REQUIRE_VERIFICATION = os.environ.get("ACCOUNTS_REQUIRE_VERIFICATION", "0") == "1"

EMAIL_RE = re.compile(r"^[^@\s]{1,64}@[^@\s]+\.[^@\s]{2,}$")
# Letters and digits only, matching what GD-Sync accepts, so names work on both backends.
USERNAME_RE = re.compile(r"^[A-Za-z0-9]{3,20}$")
SAVE_NAME_RE = re.compile(r"^[a-z0-9_\-]{1,32}$")

ph = PasswordHasher()
_DUMMY_HASH = ph.hash("timing-equaliser")

app = FastAPI(docs_url=None, redoc_url=None, openapi_url=None)


# ---------------------------------------------------------------- database
_local = threading.local()


def db() -> sqlite3.Connection:
    con = getattr(_local, "con", None)
    if con is None:
        con = sqlite3.connect(DB_PATH, timeout=10, isolation_level=None)
        con.row_factory = sqlite3.Row
        con.execute("PRAGMA journal_mode=WAL")
        con.execute("PRAGMA foreign_keys=ON")
        _local.con = con
    return con


def init_db() -> None:
    os.makedirs(os.path.dirname(DB_PATH) or ".", exist_ok=True)
    db().executescript(
        """
        CREATE TABLE IF NOT EXISTS accounts (
            id         INTEGER PRIMARY KEY,
            email      TEXT NOT NULL UNIQUE COLLATE NOCASE,
            username   TEXT NOT NULL UNIQUE COLLATE NOCASE,
            pw_hash    TEXT NOT NULL,
            verified   INTEGER NOT NULL DEFAULT 1,
            banned     INTEGER NOT NULL DEFAULT 0,
            created_at REAL NOT NULL
        );
        CREATE TABLE IF NOT EXISTS sessions (
            token_hash TEXT PRIMARY KEY,
            account_id INTEGER NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
            expires_at REAL NOT NULL
        );
        CREATE INDEX IF NOT EXISTS sessions_account ON sessions(account_id);
        CREATE TABLE IF NOT EXISTS saves (
            account_id INTEGER NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
            name       TEXT NOT NULL,
            data       TEXT NOT NULL,
            updated_at REAL NOT NULL,
            PRIMARY KEY (account_id, name)
        );
        """
    )


@app.on_event("startup")
def _startup() -> None:
    init_db()


# ---------------------------------------------------------------- helpers
def err(status: int, code: str, message: str) -> JSONResponse:
    return JSONResponse({"error": code, "message": message}, status_code=status)


def client_ip(request: Request) -> str:
    # uvicorn runs with --proxy-headers --forwarded-allow-ips=127.0.0.1, so this is
    # the real client address when the request came through Caddy.
    return request.client.host if request.client else "?"


async def json_body(request: Request):
    try:
        return json.loads(await request.body())
    except (ValueError, UnicodeDecodeError):
        return None


def _token_hash(token: str) -> str:
    return hashlib.sha256(token.encode()).hexdigest()


def auth(request: Request):
    """Returns the account row for the bearer token, or None."""
    h = request.headers.get("authorization", "")
    if not h.lower().startswith("bearer "):
        return None
    token = h[7:].strip()
    if not token:
        return None
    row = db().execute(
        "SELECT a.*, s.token_hash FROM sessions s JOIN accounts a ON a.id = s.account_id "
        "WHERE s.token_hash = ? AND s.expires_at > ?",
        (_token_hash(token), time.time()),
    ).fetchone()
    if row is None or row["banned"]:
        return None
    return row


def send_verification(email: str, account_id: int) -> None:
    """Hook for email verification. No-op for now (REQUIRE_VERIFICATION is off).
    When enabled: create a code, store it, email it, and add a POST /verify endpoint
    that sets accounts.verified = 1."""
    return None


class RateLimiter:
    """Sliding-window counter per key, in memory (single uvicorn worker)."""

    def __init__(self, limit: int, window: float):
        self.limit, self.window = limit, window
        self.hits: dict[str, deque] = defaultdict(deque)
        self.lock = threading.Lock()

    def _trim(self, q: deque, now: float) -> None:
        while q and q[0] <= now - self.window:
            q.popleft()

    def blocked(self, key: str) -> bool:
        now = time.time()
        with self.lock:
            q = self.hits[key]
            self._trim(q, now)
            return len(q) >= self.limit

    def hit(self, key: str) -> None:
        now = time.time()
        with self.lock:
            q = self.hits[key]
            self._trim(q, now)
            q.append(now)
            if len(self.hits) > 50000:  # crude memory cap
                for k in [k for k, v in self.hits.items() if not v][:25000]:
                    del self.hits[k]


login_ip = RateLimiter(20, 300)      # login attempts per IP / 5 min
login_fail = RateLimiter(8, 300)     # failed logins per email / 5 min
create_ip = RateLimiter(10, 3600)    # accounts created per IP / hour
api_ip = RateLimiter(600, 60)        # any authenticated call per IP / min


# ---------------------------------------------------------------- body size limit
class BodyLimit:
    """Pure ASGI middleware: 413 on a Content-Length over MAX_BODY; for chunked bodies,
    stop delivering data past MAX_BODY (the handler then sees invalid JSON -> 400).
    Caddy also enforces the same limit in front."""

    def __init__(self, app_):
        self.app = app_

    async def __call__(self, scope, receive, send):
        if scope["type"] != "http":
            return await self.app(scope, receive, send)
        for k, v in scope.get("headers", []):
            if k == b"content-length":
                try:
                    too_big = int(v) > MAX_BODY
                except ValueError:
                    too_big = True
                if too_big:
                    resp = err(413, "too_large", "Request body too large.")
                    return await resp(scope, receive, send)
        seen = 0

        async def limited():
            nonlocal seen
            msg = await receive()
            if msg["type"] == "http.request":
                seen += len(msg.get("body", b""))
                if seen > MAX_BODY:
                    return {"type": "http.request", "body": b"", "more_body": False}
            return msg

        return await self.app(scope, limited, send)


app.add_middleware(BodyLimit)


# ---------------------------------------------------------------- routes
@app.get("/health")
def health():
    return {"ok": True}


@app.post("/accounts")
async def create_account(request: Request):
    ip = client_ip(request)
    if create_ip.blocked(ip):
        return err(429, "rate_limited", "Too many accounts created, try again later.")
    b = await json_body(request)
    if not isinstance(b, dict):
        return err(400, "bad_request", "Expected a JSON object.")
    email = str(b.get("email", "")).strip()
    username = str(b.get("username", "")).strip()
    password = str(b.get("password", ""))
    if not EMAIL_RE.match(email) or len(email) > 254:
        return err(400, "invalid_email", "That email isn't valid.")
    if len(username) < 3:
        return err(400, "username_too_short", "Username must be at least 3 characters.")
    if len(username) > 20:
        return err(400, "username_too_long", "Username must be at most 20 characters.")
    if not USERNAME_RE.match(username):
        return err(400, "invalid_username", "Username may only use letters and digits.")
    if len(password) < 3:
        return err(400, "password_too_short", "Password must be at least 3 characters.")
    if len(password) > 20:
        return err(400, "password_too_long", "Password must be at most 20 characters.")
    con = db()
    if con.execute("SELECT 1 FROM accounts WHERE email = ?", (email,)).fetchone():
        return err(409, "email_exists", "An account with that email already exists. Log in instead.")
    if con.execute("SELECT 1 FROM accounts WHERE username = ?", (username,)).fetchone():
        return err(409, "username_exists", "That username is taken.")
    create_ip.hit(ip)
    try:
        cur = con.execute(
            "INSERT INTO accounts (email, username, pw_hash, verified, created_at) VALUES (?, ?, ?, ?, ?)",
            (email, username, ph.hash(password), 0 if REQUIRE_VERIFICATION else 1, time.time()),
        )
    except sqlite3.IntegrityError:
        return err(409, "username_exists", "That email or username is already taken.")
    if REQUIRE_VERIFICATION:
        send_verification(email, cur.lastrowid)
    return JSONResponse({"username": username}, status_code=201)


@app.post("/login")
async def login(request: Request):
    ip = client_ip(request)
    if login_ip.blocked(ip):
        return err(429, "rate_limited", "Too many login attempts, try again in a few minutes.")
    b = await json_body(request)
    if not isinstance(b, dict):
        return err(400, "bad_request", "Expected a JSON object.")
    email = str(b.get("email", "")).strip()
    password = str(b.get("password", ""))
    key = email.lower()
    if login_fail.blocked(key):
        return err(429, "rate_limited", "Too many failed logins for this account, try again in a few minutes.")
    login_ip.hit(ip)
    try:
        ttl = int(b.get("ttl", DEFAULT_TTL))
    except (TypeError, ValueError):
        ttl = DEFAULT_TTL
    ttl = max(60, min(ttl, MAX_TTL))
    con = db()
    row = con.execute("SELECT * FROM accounts WHERE email = ?", (email,)).fetchone() if email else None
    ok = False
    try:
        ok = ph.verify(row["pw_hash"] if row else _DUMMY_HASH, password) and row is not None
    except (VerificationError, InvalidHashError):
        ok = False
    if not ok:
        login_fail.hit(key)
        return err(401, "bad_credentials", "Email or password incorrect.")
    if row["banned"]:
        return err(403, "banned", "This account is banned.")
    if not row["verified"]:
        return err(403, "not_verified", "This account's email is not verified yet.")
    if ph.check_needs_rehash(row["pw_hash"]):
        con.execute("UPDATE accounts SET pw_hash = ? WHERE id = ?", (ph.hash(password), row["id"]))
    token = secrets.token_urlsafe(32)
    expires = time.time() + ttl
    now = time.time()
    con.execute("DELETE FROM sessions WHERE account_id = ? AND expires_at <= ?", (row["id"], now))
    con.execute(
        "INSERT INTO sessions (token_hash, account_id, expires_at) VALUES (?, ?, ?)",
        (_token_hash(token), row["id"], expires),
    )
    return {"token": token, "username": row["username"], "expires_at": int(expires)}


@app.post("/logout")
def logout(request: Request):
    acct = auth(request)
    if acct is None:
        return err(401, "not_logged_in", "Not logged in.")
    db().execute("DELETE FROM sessions WHERE token_hash = ?", (acct["token_hash"],))
    return Response(status_code=204)


@app.get("/saves/{name}")
def get_save(name: str, request: Request):
    ip = client_ip(request)
    if api_ip.blocked(ip):
        return err(429, "rate_limited", "Too many requests, try again shortly.")
    api_ip.hit(ip)
    if not SAVE_NAME_RE.match(name):
        return err(400, "bad_name", "Bad save name.")
    acct = auth(request)
    if acct is None:
        return err(401, "not_logged_in", "Not logged in.")
    row = db().execute(
        "SELECT data FROM saves WHERE account_id = ? AND name = ?", (acct["id"], name)
    ).fetchone()
    if row is None:
        return err(404, "not_found", "No save yet.")
    return Response(row["data"], media_type="application/json")


@app.put("/saves/{name}")
async def put_save(name: str, request: Request):
    ip = client_ip(request)
    if api_ip.blocked(ip):
        return err(429, "rate_limited", "Too many requests, try again shortly.")
    api_ip.hit(ip)
    if not SAVE_NAME_RE.match(name):
        return err(400, "bad_name", "Bad save name.")
    acct = auth(request)
    if acct is None:
        return err(401, "not_logged_in", "Not logged in.")
    b = await json_body(request)
    if not isinstance(b, dict):
        return err(400, "bad_request", "Save must be a JSON object.")
    db().execute(
        "INSERT INTO saves (account_id, name, data, updated_at) VALUES (?, ?, ?, ?) "
        "ON CONFLICT(account_id, name) DO UPDATE SET data = excluded.data, updated_at = excluded.updated_at",
        (acct["id"], name, json.dumps(b, separators=(",", ":")), time.time()),
    )
    return Response(status_code=204)
