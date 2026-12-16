class_name StoreBuild
## Is this the Steam build? (the "Steam Windows" / "Steam Linux" export presets set the feature;
## `-- --steam` tries it from the editor or any other build.)
## The Steam build leaves out what Steam does itself or doesn't allow: the self-updater, the
## server's notice / "playtest over" wall, the Spotify and music app controls (a PowerShell helper,
## and Spotify's terms rule out games) and the downloadable Custom maps. See STEAM.md.


static func steam() -> bool:
	return OS.has_feature("steam") or OS.get_cmdline_user_args().has("--steam")
