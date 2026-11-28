extends Node
## Sound effects and music. Autoload "Sfx", so anything can call Sfx.play(&"swish").
##
## The sound list and the music are set on the node in autoload/sfx.tscn as paths to the sound
## stubs, loaded when the game starts, so the editor never has to open them on its own. Each call
## site decides when its sound plays (mostly game.gd): tick/buzzer on the clock, whistle at play
## start, cheers at GET READY, end_round at BACK IT UP, win at LEVEL COMPLETE/WINNER, lose at GAME
## OVER, rim_in/swish for 2s/3s, rim_out on a miss, lightning on every bonus basket,
## leaderboard_jingle on the New Top 10 screen, button/back on menu taps. The music (hphp1) loops
## through the menus and the game and starts again from the top after a game.

## Sound name -> path of its sound stub (.hjsnd).
@export var sounds: Dictionary[StringName, String] = {}
## Copies of one sound file that may play at once. As in the original, 1: each sound file has
## one player, so playing it again starts it over (two misses close together cut the first rim
## sound short), and names that share a file (swish and button, rim_out_1 and back) share it too.
@export var max_polyphony := 1
## Path of the background music's stub. Loops by itself (set in the stub).
@export_file("*.hjsnd") var music := ""

## Help & Options > Sound. Leaderboard.sound_on sets and saves it. Off mutes everything; on
## starts the music again from the top, as the original does.
var enabled := true:
	set(value):
		var was_on := enabled
		enabled = value
		AudioServer.set_bus_mute(AudioServer.get_bus_index(&"Master"), not value)
		if value and not was_on and _music_wanted:
			play_music()

## Seconds (real time) to wait after stopping the sounds before quitting.
const QUIT_DELAY := 0.2

var _players := {}
var _music: AudioStreamPlayer
## Set by quit(): no sound starts after that.
var _quitting := false
## The music should be playing (play_music() without a stop_music() since).
var _music_wanted := false


## Makes one player per sound file and one for the music; keeps running while the game is paused.
func _ready() -> void:
	# The menus run while the game is paused.
	process_mode = Node.PROCESS_MODE_ALWAYS
	var by_file := {}
	for key in sounds:
		var path: String = sounds[key]
		if not by_file.has(path):
			var p := AudioStreamPlayer.new()
			p.stream = load(path)
			p.max_polyphony = max_polyphony
			add_child(p)
			by_file[path] = p
		_players[key] = by_file[path]
	_music = AudioStreamPlayer.new()
	_music.stream = load(music)
	add_child(_music)
	# Closing the window comes to _notification first, so the sounds stop before quitting.
	get_tree().auto_accept_quit = false


## Closing the window quits through quit(), so the sounds stop first.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		quit()


## Stops every sound and the music, waits a moment for the audio server to let go of them, then
## quits with `exit_code`. (Quitting while they play leaves them in memory at exit, which Godot
## reports as leaks.)
func quit(exit_code := 0) -> void:
	_quitting = true
	for p: AudioStreamPlayer in _players.values():
		p.stop()
	_music.stop()
	# Real time, not game time: the audio server lets go on its own clock.
	var until := Time.get_ticks_msec() + int(QUIT_DELAY * 1000.0)
	while Time.get_ticks_msec() < until:
		await get_tree().process_frame
	get_tree().quit(exit_code)


## From the top (not once quit() has started).
func play_music() -> void:
	_music_wanted = true
	if not _quitting:
		_music.play()


## Stops the music.
func stop_music() -> void:
	_music_wanted = false
	_music.stop()


## Plays a sound by name (a key in `sounds`); an unknown name only gives a warning. Does nothing
## once quit() has started.
func play(sound: StringName) -> void:
	if _quitting:
		return
	var p: AudioStreamPlayer = _players.get(sound)
	if p == null:
		push_warning("Sfx: unknown sound %s" % sound)
		return
	p.play()


## One of several sounds, picked at random.
func play_any(choices: Array[StringName]) -> void:
	play(choices.pick_random())


## Stops a sound if it's playing; an unknown name is ignored.
func stop(sound: StringName) -> void:
	var p: AudioStreamPlayer = _players.get(sound)
	if p:
		p.stop()
