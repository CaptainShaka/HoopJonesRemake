class_name AppBundle
extends RefCounted
## A copy of the original iPhone app, opened for reading: an .ipa (or any zip holding the .app),
## or an unpacked HoopJones.app folder.
##
## Files are found by name inside the .app (read("1BACK.png")), wherever the .app sits in the
## archive. Zips made on Windows store paths with backslashes; those are handled too.

## Every .app has one of these at its top level, which is how the .app is found.
const APP_MARKER := "Info.plist"
## The game's executable, used to tell Hoop Jones apart from other apps.
const EXPECTED_EXECUTABLE := "HoopJones"

var _zip: ZIPReader
## Normalised name inside the .app -> the archive's own entry name.
var _entries := {}
## For a folder: absolute path of the .app, ending in "/".
var _folder := ""


## Opens a zip/.ipa file or a folder. Returns "" or a message for the player.
func open(path: String) -> String:
	if DirAccess.dir_exists_absolute(path):
		return _open_folder(path)
	if not FileAccess.file_exists(path):
		return "Couldn't find %s." % path
	_zip = ZIPReader.new()
	if _zip.open(path) != OK:
		_zip = null
		return "%s isn't a zip or .ipa file." % path.get_file()
	var names := _zip.get_files()
	var app_root := ""
	for name in names:
		var n := name.replace("\\", "/")
		if n.ends_with(".app/" + APP_MARKER):
			var root := n.substr(0, n.length() - APP_MARKER.length())
			# Prefer the shallowest .app (the app itself, not one nested inside it).
			if app_root == "" or root.length() < app_root.length():
				app_root = root
	if app_root == "":
		return "%s doesn't contain an iPhone app." % path.get_file()
	for name in names:
		var n := name.replace("\\", "/")
		if n.begins_with(app_root) and not n.ends_with("/"):
			_entries[n.substr(app_root.length())] = name
	return _check()


## True when the .app holds a file by this name (a path relative to the .app, like "en.lproj/...").
func has(name: String) -> bool:
	if _zip:
		return _entries.has(name)
	return FileAccess.file_exists(_folder + name)


## The bytes of a file inside the .app; empty when it isn't there.
func read(name: String) -> PackedByteArray:
	if _zip:
		if not _entries.has(name):
			return PackedByteArray()
		return _zip.read_file(_entries[name])
	return FileAccess.get_file_as_bytes(_folder + name)


## Closes the zip, if one is open. Nothing to do for a folder.
func close() -> void:
	if _zip:
		_zip.close()
		_zip = null


## open() for a folder: the .app itself, an unpacked .ipa (with Payload/) or a folder holding the
## .app. Returns "" or a message for the player.
func _open_folder(path: String) -> String:
	var p := path.replace("\\", "/").trim_suffix("/")
	var candidates := [p]
	# Also accept the folder an .ipa unpacks to (with Payload/) or one holding the .app.
	for parent in [p + "/Payload", p]:
		if not DirAccess.dir_exists_absolute(parent):
			continue
		for d in DirAccess.get_directories_at(parent):
			if d.ends_with(".app"):
				candidates.append(parent + "/" + d)
	for c in candidates:
		if FileAccess.file_exists(c + "/" + APP_MARKER):
			_folder = c + "/"
			return _check()
	return "%s isn't an iPhone app folder." % path.get_file()


## "" when the opened app is Hoop Jones (it has the HoopJones executable), else a message.
func _check() -> String:
	if not has(EXPECTED_EXECUTABLE):
		return "That app isn't Hoop Jones."
	return ""
