extends SceneTree
## Loads every .gd file in the project and quits with code 1 if one doesn't compile.
##
## Run from the project folder: godot --headless --script <path to this file>
## (scripts/ci/check_game_starts.sh does). It's kept outside the Godot project, so the game never
## sees it.


func _initialize() -> void:
	var broken := 0
	var files := _gd_files("res://")
	for path in files:
		var script := load(path) as Script
		if script == null or not script.can_instantiate():
			broken += 1
			printerr("BROKEN ", path)
	print("Scripts checked: %d, broken: %d" % [files.size(), broken])
	quit(1 if broken > 0 or files.is_empty() else 0)


## Every .gd file under dir, skipping hidden folders (.godot).
func _gd_files(dir: String) -> PackedStringArray:
	var out := PackedStringArray()
	for file in DirAccess.get_files_at(dir):
		if file.get_extension() == "gd":
			out.append(dir.path_join(file))
	for sub in DirAccess.get_directories_at(dir):
		if not sub.begins_with("."):
			out.append_array(_gd_files(dir.path_join(sub)))
	return out
