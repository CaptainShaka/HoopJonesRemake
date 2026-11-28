class_name GameFolders
## Where the game looks for the player's copy of the original app, where it keeps its saves and
## the prepared art and sounds, and where it finds mods. The command-line options:
##
##   --portable         keep everything next to the game: the app in <game folder>/data, saves
##                      and prepared files in the game folder itself
##   --basedir <path>   look for the app in this folder only
##   --savedir <path>   keep saves (hoop_jones.cfg) and prepared files (original/) here
##   --moddir <path>    a folder of replacement files: one named like a file inside
##                      HoopJones.app is used instead of it (see mod_file())
##
## Each also works as --option=<path>, and names are case-insensitive. A relative --moddir is
## looked for in the working directory, then the game folder, then the user folder; other
## relative paths are taken from the working directory.
##
## Without options: the app is looked for in "data" next to the game, in the working directory
## and in the user folder (data_folders()), and saves go to the user folder (user://). The game
## folder is next to the executable, next to Hoop Jones.app on a Mac, and the repo root when
## running from the editor. A Flatpak, or a Mac app that macOS runs from a hidden copy, has none
## the player can reach, so only the user folder is used (--portable then falls back to it).
## None of this applies on the web, where there are no folders.

## Name of the folder holding the player's copy of the app.
const DATA_FOLDER := "data"
## Set inside every Flatpak sandbox (to the app's ID).
const FLATPAK_ENV := "FLATPAK_ID"
## How a Mac app's executable path ends: <folder>/Hoop Jones.app/Contents/MacOS/Hoop Jones.
const MAC_EXE_FOLDER := ".app/Contents/MacOS"
## Part of the path when macOS runs a downloaded app from its hidden copy.
const MAC_TRANSLOCATED := "/AppTranslocation/"

## Options that take a value; the rest are flags.
const _VALUE_OPTIONS := ["basedir", "savedir", "moddir"]

static var _args := {}
static var _args_read := false
## mod_folder()'s answer once worked out (null until then).
static var _mod_folder: Variant = null


## Folders searched for the app, in order. The first is the one the player is told about.
static func data_folders() -> PackedStringArray:
	var base := option("basedir")
	if base != "":
		return PackedStringArray([absolute(base)])
	var user_data := OS.get_user_data_dir().path_join(DATA_FOLDER)
	var game := game_folder()
	if game == "":
		return PackedStringArray([user_data])
	if portable():
		return PackedStringArray([game.path_join(DATA_FOLDER)])
	var out := PackedStringArray([game.path_join(DATA_FOLDER)])
	var working := absolute(".").path_join(DATA_FOLDER)
	if not out.has(working):
		out.append(working)
	out.append(user_data)
	return out


## Where saves and prepared files go, ending in "/": "user://" unless an option moves it.
static func save_folder() -> String:
	var path := option("savedir")
	if path != "":
		path = absolute(path)
	elif portable() and game_folder() != "":
		path = game_folder()
	else:
		return "user://"
	if not DirAccess.dir_exists_absolute(path):
		DirAccess.make_dir_recursive_absolute(path)
	return path.trim_suffix("/") + "/"


## The --moddir folder, or "" when there's none. Looked up once.
static func mod_folder() -> String:
	if _mod_folder == null:
		_mod_folder = _find_mod_folder(option("moddir"))
	return _mod_folder


## Resolves a --moddir value to an existing folder (see the class notes for where a relative one
## is looked for), or "" with a warning when it can't be found.
static func _find_mod_folder(path: String) -> String:
	if path == "":
		return ""
	if path.is_absolute_path() or path.begins_with("."):
		if DirAccess.dir_exists_absolute(absolute(path)):
			return absolute(path)
	else:
		for parent in [absolute("."), game_folder(), OS.get_user_data_dir()]:
			if parent != "" and DirAccess.dir_exists_absolute(parent.path_join(path)):
				return parent.path_join(path)
	push_warning("Couldn't find the mod folder \"%s\"." % path)
	return ""


## The mod's replacement for a file of the original app, or "" when there isn't one. A replacement
## has the same name, except that a sound may be a .wav standing in for an .mp4 or .m4a.
static func mod_file(source: String) -> String:
	var mods := mod_folder()
	if mods == "":
		return ""
	var names := [source]
	if source.get_extension().to_lower() in ["mp4", "m4a"]:
		names.append(source.get_basename() + ".wav")
	for name in names:
		if FileAccess.file_exists(mods.path_join(name)):
			return mods.path_join(name)
	return ""


## True when --portable was given.
static func portable() -> bool:
	return has_option("portable")


## The folder the game sits in, or "" when there's no such folder the player can get at.
static func game_folder() -> String:
	if OS.has_feature("web"):
		return ""
	if OS.has_feature("editor"):
		# Running from the editor: the repo root, beside the Godot project folder.
		return ProjectSettings.globalize_path("res://").trim_suffix("/").get_base_dir()
	return game_folder_for(OS.get_executable_path(), OS.has_feature("macos"), OS.has_environment(FLATPAK_ENV))


## game_folder() for an exported game, given where its executable is.
static func game_folder_for(exe_path: String, macos: bool, flatpak: bool) -> String:
	if flatpak:
		# A Flatpak is installed read-only under /app; its user data folder is the player's.
		return ""
	var exe_folder := exe_path.get_base_dir()
	if macos and exe_folder.ends_with(MAC_EXE_FOLDER):
		if exe_folder.contains(MAC_TRANSLOCATED):
			# macOS runs a downloaded app from a hidden read-only copy until it's been moved
			# ("App Translocation"), so the folder it was put in can't be found.
			return ""
		# ".../Games/Hoop Jones.app/Contents/MacOS" -> ".../Games/Hoop Jones" -> ".../Games"
		return exe_folder.trim_suffix(MAC_EXE_FOLDER).get_base_dir()
	return exe_folder


## An option's value ("" if not given), from the command line before or after "--".
static func option(name: String) -> String:
	return str(_options().get(name.to_lower(), ""))


## True when the option was given on the command line, with or without a value.
static func has_option(name: String) -> bool:
	return _options().has(name.to_lower())


## A path made absolute against the working directory.
static func absolute(path: String) -> String:
	path = path.replace("\\", "/")
	if path.begins_with("res://") or path.begins_with("user://"):
		return ProjectSettings.globalize_path(path)
	if path.is_absolute_path():
		return path.simplify_path()
	# A path with no res:// or user:// opens on the real file system, from the working directory.
	var working := DirAccess.open(".")
	if working == null:
		return path
	return working.get_current_dir().path_join(path).simplify_path()


## The parsed command-line options, read on first use and kept.
static func _options() -> Dictionary:
	if not _args_read:
		_args_read = true
		_args = parse_args(OS.get_cmdline_args() + OS.get_cmdline_user_args())
	return _args


## Reads "--name", "--name value" and "--name=value" into {name: value} (lowercase names; "" for
## a flag).
static func parse_args(args: PackedStringArray) -> Dictionary:
	var out := {}
	var i := 0
	while i < args.size():
		var arg := args[i]
		i += 1
		if not arg.begins_with("--") or arg == "--":
			continue
		var parts := arg.substr(2).split("=", true, 1)
		var name := parts[0].to_lower()
		if parts.size() > 1:
			out[name] = parts[1]
		elif name in _VALUE_OPTIONS and i < args.size() and not args[i].begins_with("--"):
			out[name] = args[i]
			i += 1
		else:
			out[name] = ""
	return out
