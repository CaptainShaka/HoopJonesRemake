extends Control
## The first scene. Finds the player's copy of the original app in the data folder, prepares its
## art and sounds when needed, and starts the game. The game never asks for the file: the player
## puts it in the data folder once.
##
## The data folder is "data" next to the game (next to Hoop Jones.app on a Mac, next to the repo's
## HoopJones folder when running from the editor), in the working directory, or in the game's
## user folder, which is the only one a Flatpak uses; the command-line options (--portable,
## --basedir, ...) change that. See GameFolders. Anything in it works: an .ipa, a
## .zip of HoopJones.app, or the HoopJones.app folder itself.
##
## On start:
##   - a copy in the data folder that isn't the one imported last time is imported, then the game
##     starts (a progress bar shows meanwhile);
##   - otherwise, if the prepared files are there, the game starts straight away;
##   - otherwise, if the originals saved by an earlier import are there (an update changed how
##     they're prepared), they're prepared again;
##   - otherwise a screen says where to put the file, with Try Again and Open Folder.
## Browsers can't read a folder on disk, so the web build offers a file button instead.
##
## Command line, after "--":
##   --original=<path>   import from this .ipa/.zip/.app (replaces an earlier import)

signal _web_file_ready(bytes: PackedByteArray, name: String)

## The game itself, started once everything is ready (a path, so it isn't loaded before then).
@export_file("*.tscn") var main_scene := "res://scenes/main/main.tscn"
## Stub of the original app icon, used as the window icon on desktop.
@export_file var app_icon_stub := "res://assets/sprites/ui/app_icon.hjtex"
## File types looked for in the data folder (a folder ending in .app is also accepted).
@export var bundle_extensions := PackedStringArray(["ipa", "zip"])
## Where a file picked in a web browser is kept while it's read.
@export var web_upload_path := "user://original/upload.zip"

var _importing := false
var _js_callback: JavaScriptObject

@onready var _intro: Control = %Intro
@onready var _explain: Label = %Explain
@onready var _folder: Label = %Folder
@onready var _primary: Button = %Primary
@onready var _secondary: Button = %Secondary
@onready var _drop_hint: Label = %DropHint
@onready var _working: Control = %Working
@onready var _status: Label = %Status
@onready var _bar: ProgressBar = %Bar
@onready var _error: Label = %Error


## Called by Godot when the scene starts: sets up the screens and file dropping, then imports
## from --original if given, or makes the start-up decision.
func _ready() -> void:
	print("Hoop Jones remake ", BuildInfo.details())
	_intro.hide()
	_working.hide()
	_error.hide()
	_set_up_missing_screen()
	get_window().files_dropped.connect(func(files: PackedStringArray) -> void: _import_path(files[0]))

	var args := _user_args()
	if args.has("original"):
		await _import_path(args.original)
		return
	await _start_or_import()


## The start-up decision described at the top.
func _start_or_import() -> void:
	var found := find_original()
	if found != "" and (not OriginalAssets.is_ready() or OriginalAssets.stamp().get("source", "") != source_id(found)):
		print("Importing the original game from ", found)
		await _import_path(found)
	elif OriginalAssets.is_ready():
		_start_game()
	elif OriginalAssets.has_sources():
		print("Rebuilding the original files: ", OriginalAssets.not_ready_reason())
		if await _run(func(importer: OriginalImporter) -> String: return await importer.build()):
			_start_game()
	else:
		_intro.show()


## The first copy of the original app found in the data folders, or "".
func find_original() -> String:
	if OS.has_feature("web"):
		return ""
	for folder in GameFolders.data_folders():
		if not DirAccess.dir_exists_absolute(folder):
			continue
		var files := DirAccess.get_files_at(folder)
		files.sort()
		for f in files:
			if f.get_extension().to_lower() in bundle_extensions and AppBundle.new().open(folder.path_join(f)) == "":
				return folder.path_join(f)
		var dirs := DirAccess.get_directories_at(folder)
		dirs.sort()
		for d in dirs:
			if AppBundle.new().open(folder.path_join(d)) == "":
				return folder.path_join(d)
		# An .ipa unpacked straight into the data folder (Payload/HoopJones.app).
		if AppBundle.new().open(folder) == "":
			return folder
	return ""


## Path, size and date of a file (or of a folder's Info.plist), to notice when it changes.
static func source_id(path: String) -> String:
	var file := path
	if DirAccess.dir_exists_absolute(path):
		file = path.path_join(AppBundle.APP_MARKER)
	var length := 0
	var f := FileAccess.open(file, FileAccess.READ)
	if f:
		length = f.get_length()
		f.close()
	return "%s|%d|%d" % [path, length, FileAccess.get_modified_time(file)]


## Sets the window icon from the original app (on desktop) and switches to the game scene.
func _start_game() -> void:
	if not OS.has_feature("web") and not OS.has_feature("mobile"):
		var icon := OriginalAssets.image(app_icon_stub)
		if icon:
			DisplayServer.set_icon(icon)
	# Deferred: this can run inside _ready, while the tree is still adding the boot scene.
	get_tree().change_scene_to_file.call_deferred(main_scene)


## Imports from a path and starts the game; returns true if it worked.
func _import_path(path: String) -> bool:
	if _importing:
		return false
	var bundle := AppBundle.new()
	var error := bundle.open(path)
	if error != "":
		_show_error(error)
		return false
	var id := source_id(path)
	var ok := await _run(func(importer: OriginalImporter) -> String:
		importer.source_id = id
		return await importer.import_bundle(bundle))
	bundle.close()
	if ok:
		_start_game()
	return ok


## Shows the progress screen and runs job (given an OriginalImporter, it returns "" or an error).
## Returns true if it worked; on an error, shows it on the missing-file screen.
func _run(job: Callable) -> bool:
	_importing = true
	_intro.hide()
	_error.hide()
	_working.show()
	_bar.value = 0.0
	_status.text = "Getting ready..."
	var importer := OriginalImporter.new(get_tree())
	importer.progress.connect(func(fraction: float, text: String) -> void:
		_bar.value = fraction
		_status.text = text)
	var error: String = await job.call(importer)
	_importing = false
	if error != "":
		_show_error(error)
		return false
	print("Original assets ready.")
	return true


## Logs message and shows it on the missing-file screen.
func _show_error(message: String) -> void:
	push_warning("Boot: " + message)
	_working.hide()
	_intro.show()
	_error.text = message
	_error.show()


## Fills in the screen that asks for the original app: the data folder with Try Again and Open
## Folder on desktop, or a file button on the web.
func _set_up_missing_screen() -> void:
	if OS.has_feature("web"):
		_explain.text = ("This remake uses the art and sounds of the original iPhone game, taken from "
				+ "your own copy. Choose your Hoop Jones .ipa once; it stays in this browser after that.")
		_folder.hide()
		_primary.text = "Choose Hoop Jones.ipa..."
		_primary.pressed.connect(_pick_web_file)
		_secondary.hide()
		_drop_hint.hide()
		return
	var folder := GameFolders.data_folders()[0]
	_explain.text = ("This remake uses the art and sounds of the original iPhone game, taken from "
			+ "your own copy. Put your Hoop Jones .ipa (or the HoopJones.app folder) in this folder, "
			+ "then press Try Again:")
	_folder.text = _shown_path(ProjectSettings.globalize_path(folder))
	# A Flatpak can't read files dropped from outside its sandbox.
	_drop_hint.visible = not OS.has_environment(GameFolders.FLATPAK_ENV)
	_primary.text = "Try Again"
	_primary.pressed.connect(func() -> void:
		_error.hide()
		_intro.hide()
		await _start_or_import()
		if not _importing and _intro.visible and find_original() == "":
			_show_error("Nothing found in the data folder yet."))
	_secondary.text = "Open the data folder"
	_secondary.pressed.connect(func() -> void:
		DirAccess.make_dir_recursive_absolute(folder)
		OS.shell_open(folder))


## A folder path as players write it: "~/..." for one in their home folder on Linux and macOS.
static func _shown_path(path: String) -> String:
	var home := OS.get_environment("HOME")
	if OS.has_feature("windows") or home == "" or not path.begins_with(home + "/"):
		return path
	return "~" + path.trim_prefix(home)


## Browsers can't hand over a file path, so the file's bytes are read in JavaScript, saved to
## user:// and opened from there.
func _pick_web_file() -> void:
	_js_callback = JavaScriptBridge.create_callback(func(args: Array) -> void:
		_web_file_ready.emit(JavaScriptBridge.js_buffer_to_packed_byte_array(args[0]), str(args[1])))
	JavaScriptBridge.get_interface("window").hoopJonesFile = _js_callback
	JavaScriptBridge.eval("""
		(function () {
			var input = document.createElement('input');
			input.type = 'file';
			input.accept = '.ipa,.zip';
			input.onchange = function () {
				var file = input.files[0];
				if (file) file.arrayBuffer().then(function (buf) { window.hoopJonesFile(buf, file.name); });
			};
			input.click();
		})();
	""", true)
	var picked: Array = await _web_file_ready
	var bytes: PackedByteArray = picked[0]
	OriginalImporter._make_dir(web_upload_path.get_base_dir())
	var f := FileAccess.open(web_upload_path, FileAccess.WRITE)
	f.store_buffer(bytes)
	f.close()
	await _import_path(web_upload_path)
	DirAccess.remove_absolute(web_upload_path)


## The command-line options after "--", as {name: value} ("" for a flag).
static func _user_args() -> Dictionary:
	var out := {}
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--"):
			var parts := arg.substr(2).split("=", true, 1)
			out[parts[0]] = parts[1] if parts.size() > 1 else ""
	return out
