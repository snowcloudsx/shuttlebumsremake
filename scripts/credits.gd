class_name Credits
## The words on Settings > About: credits, licences and what the game stores about you. CC BY asks
## for the author, a link, the licence and what was changed; keep this in step with CREDITS.md.

const CC := "CC BY 4.0 (creativecommons.org/licenses/by/4.0)"

const CREDITS := [
	["Loam", "Snow Studios"],
	["Loam Theme", "cobbomusic, made for Loam and used with permission"],
	["Last Lift and Blue Hour", "Original instrumentals generated with OpenAI Sound."],
	["Downhill bike", "\"Santa Cruz V10 Downhill Mountain Bicycle\" by Arsen Ismailov, sketchfab.com/fdgasd7. " + CC
		+ ". Changed: simplified, split into moving parts, resized textures, markings removed."],
	["Varg", "\"Stark Varg Mx1\" by Hari Yojuta, sketchfab.com/hariroosi30. " + CC
		+ ". Changed: rigged, thinned, linkage and proportions fitted."],
	["MX 450 Orange", "\"KTM 450 SX-F 2026 (fan model)\" by Dorik, sketchfab.com/Dorik153. " + CC
		+ ". Changed: rigged, thinned, stickers and lettering removed."],
	["MX 450 Red", "\"(FREE) Honda CRF 450\" by Jacobdesigns, sketchfab.com/3d-models/free-honda-crf-450-c80f0e732e844580af412958c9d67315. " + CC
		+ ". Changed: rigged, scaled, thinned, lettering removed."],
	["Bunny", "\"Bunny Furry (Commission)\" by Colin.Greenall, sketchfab.com/Colin.Greenall. " + CC
		+ ". Changed: longer shirt, clothes and body edited, smaller texture, fitted to the game's rider."],
	["Full face helmet", "\"Motocross Helmet (Final)\" by Sharpsterman, sketchfab.com/Sharpsterman. " + CC
		+ ". Changed: smaller textures, stickers removed, fitted to the rider."],
	["Goggles", "\"Ski Goggles\" by BlurryRender, sketchfab.com/arjunmano10. " + CC
		+ ". Changed: smaller textures, reshaped, recoloured."],
	["BMX freewheel sound", "\"BMX bike pedaling and wheel hub spinning or fishing reel\" by byjoshberry, freesound.org/s/460345. " + CC
		+ ". Changed: cut, filtered and looped."],
	["Other sounds", "_stubb, ChemiCatz and jodybruchon on freesound.org (CC0)"],
	["Rider body", "Made with MakeHuman (CC0)"],
	["Ground, rock, bark, leaves, cloth, skies and furniture", "Poly Haven, polyhaven.com (CC0)"],
	["Virgin Ridges", "Elevation data from the U.S. Geological Survey 3D Elevation Program (public domain)."],
	["City maps", "© OpenStreetMap contributors, openstreetmap.org/copyright. Open Database License (ODbL)."],
	["Fonts", "IBM Plex by IBM, Barlow by Jeremy Tribby. SIL Open Font License 1.1."],
	["Engine", "Godot Engine, godotengine.org. MIT licence."],
]

const PRIVACY := [
	["Without an account", "You can ride, build and save with no account. Your saves stay on this computer."],
	["Your account", "If you sign up, the server keeps your rider name, your password (scrambled, never as you typed it), "
		+ "your friends, race times and what you share. Your outfit, level and XP can be saved to it too. No email or real name is asked for."],
	["Riding online", "While you ride online, other riders see your rider name, look, position and chat messages."],
	["Anonymous stats", "How long you play, what you spend it on, which maps and options, and keyboard or controller, with a random number "
		+ "for this install. Not your name, account, chat or IP address. Turn it off: Settings > Online > Anonymous stats."],
	["Server logs", "Like any website, the server's log has the IP address of each connection. It's used to limit abuse and fix problems."],
	["Never", "Your data isn't sold and there are no ads."],
	["Riders and maps you don't want to see", "Press Report on a shared map, look or moveset to flag it. In chat, /mute <name> hides a rider's messages."],
]


## [[name, text], ...] for Settings > About > Licences: Godot's own, then the parts it's built from.
static func licences() -> Array:
	var out := []
	# a row per paragraph: short rows scroll well on a controller
	for para: String in Engine.get_license_text().strip_edges().split("\n\n", false):
		out.append(["Godot Engine" if out.is_empty() else "", para if para.begins_with("Copyright") else para.replace("\n", " ")])
	var parts := PackedStringArray()
	for c: Dictionary in Engine.get_copyright_info():
		if str(c["name"]) == "Godot Engine":
			continue
		var kinds := {}
		for p: Dictionary in c["parts"]:
			kinds[str(p["license"])] = true
		parts.append("%s (%s)" % [c["name"], ", ".join(PackedStringArray(kinds.keys()))])
	for i in range(0, parts.size(), 10):
		out.append(["Parts of the engine by others" if i == 0 else "", ", ".join(parts.slice(i, i + 10))])
	if not OS.has_feature("web"):
		out.append(["Full licence texts", "In THIRD_PARTY_LICENSES.txt next to the game (Steam), or at godotengine.org/license."])
	return out


## Every licence in full, for THIRD_PARTY_LICENSES.txt (tools/steam_build.py).
static func full_text() -> String:
	var t := "LOAM: CREDITS AND THIRD PARTY LICENCES\n\n"
	for c: Array in CREDITS:
		t += "%s\n  %s\n\n" % c
	t += "\n======== Godot Engine ========\n\n" + Engine.get_license_text() + "\n"
	t += "\n======== Parts of the engine by others ========\n\n"
	for c: Dictionary in Engine.get_copyright_info():
		t += str(c["name"]) + "\n"
		for p: Dictionary in c["parts"]:
			for who: String in p["copyright"]:
				t += "  (c) %s\n" % who
			t += "  Licence: %s\n" % p["license"]
		t += "\n"
	var all := Engine.get_license_info()
	for k: String in all:
		t += "\n======== %s ========\n\n%s\n" % [k, all[k]]
	return t
