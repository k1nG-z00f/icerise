extends Node
## Account login + cloud save document. Only used in online modes when the player
## signs in; otherwise everything stays in local user:// saves.
##
## Two backends behind the same functions:
##  - GD-Sync accounts/documents (Net.Mode.ONLINE).
##  - Our own HTTPS accounts API on SRV54 (server/accounts/), used when Net runs
##    in DEDICATED mode, or always with `-- --cloud=http` (testing).
##    `-- --accounts-url=https://...` overrides API_URL.
##
## The save is one document at DOC_PATH holding {"v": VERSION, "blob": var_to_str(data)}
## so Godot types (ints, nested arrays, etc.) survive the JSON round trip unchanged.
## Writes are debounced (SAVE_INTERVAL) and flushed when leaving the world.

signal status(message: String)

const DOC_PATH := "saves/main"
const VERSION := 1
const SAVE_INTERVAL := 10.0
const API_URL := "https://icerise-api.mpayette.com"
const SESSION_TTL := 7 * 86400

var api_url := API_URL
var _force_http := false
## Bearer token for the HTTP backend (never printed).
var _token := ""

var logged_in := false
var username := ""
## Last document read from (or written to) the cloud. Empty if none exists yet.
var doc := {}
var has_doc := false
## Set when login was refused because the email is unverified (menu shows a code field).
## Not cleared by reset(), so the menu can read it after Net.stop().
var needs_verification := false

var _pending := {}
var _dirty := false
var _saving := false
var _timer: Timer


func _ready() -> void:
	_timer = Timer.new()
	_timer.wait_time = SAVE_INTERVAL
	_timer.timeout.connect(_on_timer)
	add_child(_timer)
	_timer.start()
	for a in OS.get_cmdline_user_args():
		if a == "--cloud=http":
			_force_http = true
		elif a.begins_with("--accounts-url="):
			api_url = a.trim_prefix("--accounts-url=").trim_suffix("/")


## True when the HTTP (SRV54) backend is in use instead of GD-Sync.
func uses_http() -> bool:
	if Net.mode == Net.Mode.OFFLINE or Net.mode == Net.Mode.LOCAL:
		return false
	return _force_http or Net.mode == Net.Mode.get("DEDICATED", -1)


## True when progress should go to the cloud.
func active() -> bool:
	return logged_in and (Net.mode == Net.Mode.ONLINE or uses_http())


# ---------------------------------------------------------------- accounts
## Runs the whole sign-in step the menu asked for (Net.login_email etc.): resend code,
## verify, create, or plain login, then fetch(). Returns "" on success, else a
## readable error. A "resend code" request always returns its message as an error
## so the caller goes back to the menu.
func login_flow() -> String:
	if Net.resend_code_only:
		return await resend_code(Net.login_email, Net.login_password)
	var err: String
	if Net.verify_code != "":
		err = await verify_and_sign_in(Net.login_email, Net.verify_code, Net.login_password)
	elif Net.create_username != "":
		err = await create_and_sign_in(Net.login_email, Net.create_username, Net.login_password)
	else:
		err = await sign_in(Net.login_email, Net.login_password)
	if err == "":
		err = await fetch()
	return err  # the caller (Net) logs and shows any error


## Returns "" on success, else a readable error.
func sign_in(email: String, password: String) -> String:
	status.emit("Logging in...")
	if uses_http():
		return await _http_sign_in(email, password)
	var got := [""]
	var on_login := func(u: String) -> void: got[0] = u
	GDSync.account_logged_in.connect(on_login)
	var r: Dictionary = await GDSync.account_login(email, password, 7 * 86400)
	var code: int = int(r.get("Code", 1))
	if code != ENUMS.ACCOUNT_LOGIN_RESPONSE_CODE.SUCCESS:
		GDSync.account_logged_in.disconnect(on_login)
		needs_verification = code == ENUMS.ACCOUNT_LOGIN_RESPONSE_CODE.NOT_VERIFIED
		print("[Cloud] login failed, code %d: %s" % [code, _login_error(code, r)])
		return _login_error(code, r)
	# GD-Sync emits account_logged_in(username) deferred; give it a few frames.
	for i in 10:
		if got[0] != "":
			break
		await get_tree().process_frame
	GDSync.account_logged_in.disconnect(on_login)
	logged_in = true
	username = got[0] if got[0] != "" else email.get_slice("@", 0)
	print("[Cloud] logged in as %s" % username)
	return ""


## Creates the account, then logs in. Returns "" on success.
func create_and_sign_in(email: String, user: String, password: String) -> String:
	status.emit("Creating account...")
	if uses_http():
		var r := await _api(HTTPClient.METHOD_POST, "/accounts", {"email": email, "username": user, "password": password})
		if r.status != 201:
			print("[Cloud] account creation failed (HTTP %d)" % r.status)
			return _api_error(r, "Account creation failed")
		print("[Cloud] account created")
		return await sign_in(email, password)
	var code: int = await GDSync.account_create(email, user, password)
	if code != ENUMS.ACCOUNT_CREATION_RESPONSE_CODE.SUCCESS:
		return _create_error(code)
	print("[Cloud] account created")
	return await sign_in(email, password)


## Confirms the account's email with the emailed code, then logs in. Returns "" on success.
func verify_and_sign_in(email: String, code: String, password: String) -> String:
	status.emit("Verifying email...")
	if uses_http():
		# The SRV54 API has no email verification yet (server hook only).
		needs_verification = false
		return await sign_in(email, password)
	var r: int = await GDSync.account_verify(email, code.strip_edges(), 7 * 86400)
	if r != ENUMS.ACCOUNT_VERIFICATION_RESPONSE_CODE.SUCCESS and r != ENUMS.ACCOUNT_VERIFICATION_RESPONSE_CODE.ALREADY_VERIFIED:
		match r:
			ENUMS.ACCOUNT_VERIFICATION_RESPONSE_CODE.INCORRECT_CODE: return "That verification code is incorrect."
			ENUMS.ACCOUNT_VERIFICATION_RESPONSE_CODE.CODE_EXPIRED: return "That code expired. Press 'Resend code'."
			ENUMS.ACCOUNT_VERIFICATION_RESPONSE_CODE.BANNED: return "This account is banned."
		return "Verification failed: %s." % _common_error(r)
	print("[Cloud] email verified")
	needs_verification = false
	return await sign_in(email, password)


## Emails a fresh verification code. Returns a message for the player.
func resend_code(email: String, password: String) -> String:
	if uses_http():
		return "Email verification is off - just log in."
	var r: int = await GDSync.account_resend_verification_code(email, password)
	match r:
		ENUMS.ACCOUNT_RESEND_VERIFICATION_RESPONSE_CODE.SUCCESS: return "A new code was sent to %s." % email
		ENUMS.ACCOUNT_RESEND_VERIFICATION_RESPONSE_CODE.ON_COOLDOWN: return "Wait for the previous code to expire before asking for a new one."
		ENUMS.ACCOUNT_RESEND_VERIFICATION_RESPONSE_CODE.ALREADY_VERIFIED: return "That account is already verified - just log in."
		ENUMS.ACCOUNT_RESEND_VERIFICATION_RESPONSE_CODE.VERIFICATION_DISABLED: return "Email verification is off - just log in."
		ENUMS.ACCOUNT_RESEND_VERIFICATION_RESPONSE_CODE.EMAIL_OR_PASSWORD_INCORRECT: return "Email or password incorrect."
	return "Could not resend code: %s." % _common_error(r)


func sign_out() -> void:
	if logged_in and uses_http():
		await _api(HTTPClient.METHOD_POST, "/logout")
	elif logged_in and Net.mode == Net.Mode.ONLINE:
		await GDSync.account_logout()
	reset()


func reset() -> void:
	logged_in = false
	username = ""
	_token = ""
	doc = {}
	has_doc = false
	_pending = {}
	_dirty = false


# ---------------------------------------------------------------- documents
## Reads the save document. Returns "" on success (including "no save yet").
func fetch() -> String:
	if not logged_in:
		return "Not logged in."
	status.emit("Loading cloud save...")
	var res: Variant = {}
	if uses_http():
		var hr := await _api(HTTPClient.METHOD_GET, "/" + DOC_PATH)
		if hr.status == 404:
			doc = {}
			has_doc = false
			print("[Cloud] no cloud save yet")
			return ""
		if hr.status != 200:
			return _api_error(hr, "Could not load cloud save")
		res = hr.body
	else:
		var r: Dictionary = await GDSync.account_get_document(DOC_PATH)
		var code: int = int(r.get("Code", 1))
		if code == ENUMS.ACCOUNT_GET_DOCUMENT_RESPONSE_CODE.DOESNT_EXIST:
			doc = {}
			has_doc = false
			print("[Cloud] no cloud save yet")
			return ""
		if code != ENUMS.ACCOUNT_GET_DOCUMENT_RESPONSE_CODE.SUCCESS:
			return "Could not load cloud save (%s)." % _common_error(code)
		res = r.get("Result", {})
	var parsed: Variant = null
	if res is Dictionary and res.has("blob"):
		parsed = str_to_var(str(res.blob))
	if parsed is Dictionary:
		doc = parsed
		has_doc = true
		print("[Cloud] loaded cloud save: level %s, cash %s" % [doc.get("level", "?"), doc.get("cash", "?")])
	else:
		doc = {}
		has_doc = false
		push_warning("[Cloud] cloud save unreadable, starting from local data")
	return ""


## Queue a save; written within SAVE_INTERVAL or on flush().
func queue(data: Dictionary) -> void:
	if not active():
		return
	_pending = data.duplicate(true)
	_dirty = true


## Pick the save to play with: the cloud document, unless the local save is newer
## (e.g. the game was closed before the last cloud write went out). Returns {} if
## neither exists. A newer local save is queued for upload.
func choose(local: Dictionary) -> Dictionary:
	var cloud_t: float = float(doc.get("saved_at", 0.0)) if has_doc else -1.0
	var local_t: float = float(local.get("saved_at", 0.0)) if not local.is_empty() else -1.0
	if local_t > cloud_t:
		print("[Cloud] local save is newer than cloud copy; uploading it")
		queue(local)
		return local
	return doc if has_doc else {}


## Write any queued save now. Safe to await from quit paths.
func flush() -> void:
	if not _dirty or not active():
		return
	while _saving:
		await get_tree().process_frame
	if not _dirty:
		return
	_saving = true
	_dirty = false
	var data := _pending
	var body := {"v": VERSION, "blob": var_to_str(data)}
	var ok := false
	var why := ""
	if uses_http():
		var hr := await _api(HTTPClient.METHOD_PUT, "/" + DOC_PATH, body)
		ok = hr.status == 204 or hr.status == 200
		why = _api_error(hr, "save failed")
	else:
		var code: int = await GDSync.account_document_set(DOC_PATH, body)
		ok = code == ENUMS.ACCOUNT_DOCUMENT_SET_RESPONSE_CODE.SUCCESS
		why = _common_error(code)
	_saving = false
	if ok:
		doc = data
		has_doc = true
		print("[Cloud] saved (level %s, cash %s)" % [data.get("level", "?"), data.get("cash", "?")])
	else:
		_dirty = true  # retry next tick
		push_warning("[Cloud] save failed: %s" % why)


func _on_timer() -> void:
	if _dirty:
		flush()


## GD-Sync's DataController owns the actual quit (it always calls get_tree().quit()
## after its own logout bookkeeping), so here we only save locally and fire a
## best-effort cloud write. The local save is timestamped and wins at next login if
## it is newer than the cloud copy, so nothing is lost if that write gets cut off.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		var world := get_tree().current_scene
		if world and "local_player" in world and world.local_player:
			world.local_player.inventory.save()
		if _dirty:
			flush()


# ---------------------------------------------------------------- HTTP backend (SRV54)
func _http_sign_in(email: String, password: String) -> String:
	_token = ""
	var r := await _api(HTTPClient.METHOD_POST, "/login", {"email": email, "password": password, "ttl": SESSION_TTL})
	if r.status != 200 or not (r.body is Dictionary) or str(r.body.get("token", "")) == "":
		var b: Variant = r.body
		needs_verification = b is Dictionary and str(b.get("error", "")) == "not_verified"
		print("[Cloud] login failed (HTTP %d %s)" % [r.status, b.get("error", "") if b is Dictionary else ""])
		return _api_error(r, "Login failed")
	_token = str(r.body.token)
	needs_verification = false
	logged_in = true
	username = str(r.body.get("username", email.get_slice("@", 0)))
	print("[Cloud] logged in as %s (accounts server)" % username)
	return ""


## One API call. Returns {"status": HTTP code (0 = no response), "body": parsed JSON or null}.
func _api(method: int, path: String, body: Variant = null) -> Dictionary:
	var req := HTTPRequest.new()
	req.timeout = 15.0
	add_child(req)
	var headers := PackedStringArray(["Accept: application/json"])
	var payload := ""
	if body != null:
		headers.append("Content-Type: application/json")
		payload = JSON.stringify(body)
	if _token != "":
		headers.append("Authorization: Bearer " + _token)
	if req.request(api_url + path, headers, method, payload) != OK:
		req.queue_free()
		return {"status": 0, "body": null}
	var res: Array = await req.request_completed
	req.queue_free()
	if int(res[0]) != HTTPRequest.RESULT_SUCCESS:
		push_warning("[Cloud] accounts server unreachable (result %d)" % int(res[0]))
		return {"status": 0, "body": null}
	var raw: PackedByteArray = res[3]
	var parsed: Variant = null
	if raw.size() > 0:
		parsed = JSON.parse_string(raw.get_string_from_utf8())
	return {"status": int(res[1]), "body": parsed}


func _api_error(r: Dictionary, what: String) -> String:
	if int(r.status) == 0:
		return "%s: could not reach the account server." % what
	var b: Variant = r.body
	if b is Dictionary and b.has("message"):
		return str(b.message)
	return "%s (HTTP %d)." % [what, int(r.status)]


# ---------------------------------------------------------------- errors
func _common_error(code: int) -> String:
	match code:
		1: return "no response from server"
		2: return "data cap reached"
		3: return "too many requests, try again shortly"
		4: return "no database is set up for this game"
		5: return "not logged in"
		6: return "storage full"
	return "error %d" % code


func _login_error(code: int, r: Dictionary) -> String:
	match code:
		ENUMS.ACCOUNT_LOGIN_RESPONSE_CODE.EMAIL_OR_PASSWORD_INCORRECT:
			return "Email or password incorrect."
		ENUMS.ACCOUNT_LOGIN_RESPONSE_CODE.NOT_VERIFIED:
			return "Check your email for a verification code, enter it below, then press Play Online."
		ENUMS.ACCOUNT_LOGIN_RESPONSE_CODE.BANNED:
			return "This account is banned."
		ENUMS.ACCOUNT_LOGIN_RESPONSE_CODE.EXPIRED_SESSION:
			return "Session expired, log in again."
	return "Login failed: %s." % _common_error(code)


func _create_error(code: int) -> String:
	match code:
		ENUMS.ACCOUNT_CREATION_RESPONSE_CODE.INVALID_EMAIL: return "That email isn't valid."
		ENUMS.ACCOUNT_CREATION_RESPONSE_CODE.INVALID_USERNAME: return "That username isn't allowed."
		ENUMS.ACCOUNT_CREATION_RESPONSE_CODE.EMAIL_ALREADY_EXISTS: return "An account with that email already exists. Log in instead."
		ENUMS.ACCOUNT_CREATION_RESPONSE_CODE.USERNAME_ALREADY_EXISTS: return "That username is taken."
		ENUMS.ACCOUNT_CREATION_RESPONSE_CODE.USERNAME_TOO_SHORT: return "Username must be at least 3 characters."
		ENUMS.ACCOUNT_CREATION_RESPONSE_CODE.USERNAME_TOO_LONG: return "Username must be at most 20 characters."
		ENUMS.ACCOUNT_CREATION_RESPONSE_CODE.PASSWORD_TOO_SHORT: return "Password must be at least 3 characters."
		ENUMS.ACCOUNT_CREATION_RESPONSE_CODE.PASSWORD_TOO_LONG: return "Password must be at most 20 characters."
	return "Account creation failed: %s." % _common_error(code)
