extends SceneTree
## Writes THIRD_PARTY_LICENSES.txt for the Steam build:
##   godot --headless --path . --script tools/write_licences.gd -- <file>


func _initialize() -> void:
	var t := Credits.full_text()
	for f: String in ["OFL.txt", "OFL-IBMPlex.txt"]:
		t += "\n======== %s ========\n\n%s\n" % [f, FileAccess.get_file_as_string("res://assets/fonts/" + f)]
	var out := FileAccess.open(OS.get_cmdline_user_args()[0], FileAccess.WRITE)
	out.store_string(t)
	out.close()
	print("LICENCES %d characters" % t.length())
	quit()
