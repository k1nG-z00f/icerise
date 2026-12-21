extends Node
## Optional Steam integration (GodotSteam GDExtension). The game works the same without
## Steam: when the addon is missing (the dedicated server ships without it), Steam isn't
## running, or init fails, every call here is a quiet no-op.
##
## App ID: 480 (Valve's "Spacewar" test app) until IceRise has its own. Override with
## `-- --steam-appid=<id>` or [steam] app_id in user://settings.cfg.
##
## Achievement API names must match the ones created in Steamworks; Spacewar doesn't have
## them, so on 480 unlocks are logged and ignored by Steam.

const TEST_APP_ID := 480

## API name -> what earns it (for the Steamworks setup later).
const ACHIEVEMENTS := {
	"FIRST_EVENT": "Complete a world event",
	"FIRST_HEATCORE": "Extract heatcore from a heat vent",
	"LEVEL_10": "Reach level 10",
	"LEVEL_30": "Reach level 30",
	"RIMEWYRM": "Defeat the Rimewyrm",
}

var active := false
var app_id := TEST_APP_ID
var persona := ""
var _steam: Object = null


func _ready() -> void:
	if DisplayServer.get_name() == "headless" or "--server-mode" in OS.get_cmdline_user_args():
		return
	if not Engine.has_singleton("Steam"):
		print("[Steam] GodotSteam not available; running without Steam")
		return
	app_id = _read_app_id()
	_steam = Engine.get_singleton("Steam")
	var res: Dictionary = _steam.call("steamInitEx", app_id, true)
	if int(res.get("status", 1)) != 0:
		print("[Steam] not started (%s); running without Steam" % res.get("verbal", "unknown"))
		_steam = null
		return
	active = true
	persona = str(_steam.call("getPersonaName"))
	print("[Steam] started, app %d, signed in as %s" % [app_id, persona])
	set_presence("In the main menu")


func _read_app_id() -> int:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--steam-appid="):
			return int(a.trim_prefix("--steam-appid="))
	var cfg := ConfigFile.new()
	if cfg.load("user://settings.cfg") == OK:
		return int(cfg.get_value("steam", "app_id", TEST_APP_ID))
	return TEST_APP_ID


## Shown on the player's Steam friends list.
func set_presence(text: String) -> void:
	if not active:
		return
	_steam.call("setRichPresence", "status", text)
	_steam.call("setRichPresence", "steam_display", "#Status")


func unlock(api_name: String) -> void:
	if not ACHIEVEMENTS.has(api_name):
		push_warning("[Steam] unknown achievement %s" % api_name)
		return
	if not active:
		return
	var got: Dictionary = _steam.call("getAchievement", api_name)
	if got.get("achieved", false):
		return
	if not got.get("ret", false):
		print("[Steam] achievement %s isn't set up for app %d" % [api_name, app_id])
		return
	_steam.call("setAchievement", api_name)
	_steam.call("storeStats")
	print("[Steam] unlocked %s" % api_name)


func on_level(level: int) -> void:
	if level >= 10:
		unlock("LEVEL_10")
	if level >= 30:
		unlock("LEVEL_30")
