# Accounts + cloud-save API (SRV54)

Replaces GD-Sync accounts/documents for the dedicated-server mode. Python FastAPI +
SQLite, behind Caddy (automatic Let's Encrypt) at `https://icerise-api.mpayette.com`.

| Method | Path | Body / auth | Result |
|---|---|---|---|
| POST | `/accounts` | `{email, username (3-20 letters/digits), password (3-20)}` | 201 `{username}`; 400/409 errors |
| POST | `/login` | `{email, password, ttl?}` (ttl seconds, default 7 d, max 30 d) | 200 `{token, username, expires_at}`; 401 / 403 `not_verified` / 429 |
| POST | `/logout` | `Authorization: Bearer <token>` | 204 |
| GET | `/saves/main` | bearer | 200 JSON document, 404 none yet |
| PUT | `/saves/main` | bearer, JSON object | 204 |
| GET | `/health` | | `{"ok": true}` |

Errors are `{"error": "<code>", "message": "<text for the player>"}`.

Security: argon2id password hashes; tokens are random and stored only as SHA-256;
login rate-limited per IP (20 / 5 min) and per email (8 failures / 5 min); account
creation 10 / hour per IP; request bodies capped at 1 MiB (Caddy and the app).
Email verification hook: set `ACCOUNTS_REQUIRE_VERIFICATION=1` in the unit and
implement `send_verification()` plus a `/verify` endpoint in `app.py`.

## On SRV54
- Code: `/opt/icerise-accounts` (venv in `venv/`), user `icerise-accounts`.
- Data: `/var/lib/icerise-accounts/accounts.db` (back this up).
- Service: `systemctl status icerise-accounts` (uvicorn on 127.0.0.1:8710).
- TLS proxy: `/etc/caddy/Caddyfile` (only this hostname; nginx stays disabled).
  Logs: `/var/log/caddy/icerise-api.log`, `journalctl -u icerise-accounts`.

## Deploy / update
```powershell
scp -r server/accounts srv54:/tmp/icerise-accounts
ssh srv54 "sed -i 's/\r$//' /tmp/icerise-accounts/*; bash /tmp/icerise-accounts/deploy.sh"
ssh srv54 "python3 /tmp/icerise-accounts/smoke_test.py http://127.0.0.1:8710"
```
The smoke test creates a throwaway `smoke…` account each run.

## Game side
`game/autoload/CloudSave.gd` uses this API when `Net.mode == DEDICATED`, or in any
online mode with `-- --cloud=http`; `-- --accounts-url=<url>` overrides the URL.
GD-Sync stays the backend for `Net.Mode.ONLINE`.
