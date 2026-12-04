class_name PackConfig
extends RefCounted
## Settings of the on-demand resource pack downloader (SEN-C-425; plan SEN-C-419 §2.2).
##
## Every value can be changed without code: the project settings under `sensen/packs/` (project.godot, or a feature
## override such as `packs/base_url.mobile`), or a PackConfig handed to the Packs service.
## Defaults:
## - base_url: the existing US download host (Q-685), one directory per platform. Its layout (SEN-C-426, C-425#15):
##   `latest.json` (the only file that changes: {content_version, manifest, signature}, paths relative to base_url),
##   `manifests/<N>/manifest.json` and `.sig` (immutable), and every pack file `<id>-<sha256 12>.pck` (immutable, Range).
## - cache limit 500 MB and retry delays 1, 2, 5 s: PM's configurable defaults (C-416#19).
## - ask above 50 MB: the owner's Q-686, packs download automatically on any network, including mobile data; only a
##   single pack over 50 MB waits for the player's confirmation first. Godot cannot tell Wi-Fi from mobile data, so
##   the same rule applies on every network.
## MB is 1,000,000 bytes, as phones show storage.

const MB := 1000 * 1000
## The platform directory (android, ios) goes after this.
const DEFAULT_ROOT_URL := "https://download-us.sensenjoy.cn:8443/farm/packs"
const DEFAULT_LATEST := "latest.json"
const DEFAULT_CACHE_LIMIT_MB := 500
const DEFAULT_ASK_ABOVE_MB := 50
const DEFAULT_RETRY_DELAYS := [1.0, 2.0, 5.0]
## Disk space left free beyond what a download needs.
const DEFAULT_SPACE_RESERVE_MB := 10
const SETTING := "sensen/packs/"

## The manifest's platform field this build loads (packs carry platform-specific texture formats).
var platform := "ios" if OS.has_feature("ios") else "android"
var base_url := DEFAULT_ROOT_URL + "/" + platform
var latest_name := DEFAULT_LATEST
## Where packs, the accepted manifest and the bookkeeping live: the app's private storage (cleared with its data).
var root := "user://packs"
var cache_limit_bytes := DEFAULT_CACHE_LIMIT_MB * MB
var ask_above_bytes := DEFAULT_ASK_ABOVE_MB * MB
var retry_delays: Array = DEFAULT_RETRY_DELAYS.duplicate()
var space_reserve_bytes := DEFAULT_SPACE_RESERVE_MB * MB
## The lowest manifest content version this build accepts (a newer app can refuse older content).
var min_content_version := 1
var public_key_pem: String = preload("res://modules/packs/pack_key.gd").PEM

## The configuration from the project settings.
static func from_project() -> PackConfig:
	var c := PackConfig.new()
	c.base_url = str(ProjectSettings.get_setting(SETTING + "base_url", c.base_url)).strip_edges().trim_suffix("/")
	c.latest_name = str(ProjectSettings.get_setting(SETTING + "latest", DEFAULT_LATEST))
	c.cache_limit_bytes = int(float(ProjectSettings.get_setting(SETTING + "cache_limit_mb", DEFAULT_CACHE_LIMIT_MB)) * MB)
	c.ask_above_bytes = int(float(ProjectSettings.get_setting(SETTING + "ask_above_mb", DEFAULT_ASK_ABOVE_MB)) * MB)
	var delays = ProjectSettings.get_setting(SETTING + "retry_delays", DEFAULT_RETRY_DELAYS)
	if delays is Array:
		c.retry_delays = (delays as Array).map(func(d): return maxf(0.0, float(d)))
	c.min_content_version = maxi(1, int(ProjectSettings.get_setting(SETTING + "min_content_version", 1)))
	return c

func latest_url() -> String:
	return url(latest_name)

## A path relative to base_url (checked by the caller: PackManifest.relative_path_ok, or a pack file name).
func url(relative: String) -> String:
	return base_url.trim_suffix("/") + "/" + relative
