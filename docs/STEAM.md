# Steam

`game/autoload/SteamService.gd` wraps GodotSteam (GDExtension, `addons/godotsteam`).
Steam is optional: without the Steam client, without the addon (the dedicated server is
deployed without it) or if init fails, the game runs exactly as before.

## Phase 1 (done, on test App ID 480 "Spacewar")

- Starts Steam at launch with embedded callbacks.
- Pre-fills the main-menu name with the Steam name when no name is saved.
- Rich presence: "In the main menu", "Playing solo / co-op in the Greenmelt",
  "Exploring the Greenmelt online".
- Achievements, unlocked by the local player:

| API name | Earned by |
|---|---|
| `FIRST_EVENT` | completing a world event at the site |
| `FIRST_HEATCORE` | extracting heatcore from a heat vent |
| `LEVEL_10` / `LEVEL_30` | reaching that level |
| `RIMEWYRM` | defeating the Rimewyrm |

On 480 these don't exist, so Steam ignores them (the log says so).

## When IceRise has its own App ID

1. Set it: `[steam] app_id=<id>` in `user://settings.cfg` for testing, then change
   `TEST_APP_ID` in `SteamService.gd` before shipping.
2. In Steamworks, create the five achievements above with the same API names, and a
   rich-presence localization file with a `#Status` token: `"#Status" "%status%"`.
3. Phase 2, sign in with Steam: `Steam.getAuthTicketForWebApi("icerise-accounts")`,
   send the ticket to a new `/login/steam` endpoint on the accounts API, which checks it
   with `ISteamUserAuth/AuthenticateUserTicket` using a publisher Web API key (kept on the
   server only) and maps the SteamID to an account.
4. Phase 3: Steam Input for controllers, SteamPipe depots for builds, store page.

Dev runs and test exports use `--steam-appid=<id>` to override the App ID.
