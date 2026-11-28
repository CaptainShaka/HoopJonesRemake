extends Node
## The app shell: menus -> game -> (New Top 10 + name entry) -> menus.
##
## Start makes a new Game scene. When it finishes, a score that makes the top 10 goes through
## LeaderboardEntry (jingle, place, name) to the My Top 10 screen; anything else goes back to the
## Main Menu. Game.help_requested pauses the game under How To Play until Return.

## A fresh one is made for each game.
@export var game_scene: PackedScene
## Saves battery in the menus: there Godot only redraws the screen when something on it changes
## (OS.low_processor_usage_mode). Off from Start until the menus are back, so play, the New Top 10
## Score screen and name entry draw every frame on time.
@export var low_processor_menus := true

var _game: Game = null
## True from Start until the game is added: the menu flip takes a few frames, and a second Start
## in that time must not make a second game.
var _starting := false
## The game is paused because the app stopped being the one in front (see _notification).
var _paused_for_focus := false

@onready var _game_holder: Node2D = $GameHolder
@onready var _menu: Control = $Menu
@onready var _leaderboard_entry: Control = $LeaderboardEntry
@onready var _tap_to_start: TapToStart = $TapToStart


## Connects the menu, takes the first tap on the web, then starts the music.
func _ready() -> void:
	print("Hoop Jones ", BuildInfo.details())
	_menus_idle(true)
	_menu.start_requested.connect(_start_game)
	_menu.help_closed.connect(func() -> void: get_tree().paused = false)
	if _tap_to_start.is_needed():
		# Web: the browser keeps sound off until the first tap, so take that tap here.
		_menu.hide()
		await _tap_to_start.run()
		_menu.show()
	# Starts with the main menu and keeps looping through the game.
	Sfx.play_music()


## As in the original, a game pauses when the app stops being the one in front (a call, the home
## screen, another window or browser tab) and carries on when it's back. A game that is already
## paused, under How To Play or the Quit Game alert, is left as it is.
func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED:
			if _game and not get_tree().paused:
				_paused_for_focus = true
				get_tree().paused = true
		NOTIFICATION_APPLICATION_FOCUS_IN, NOTIFICATION_APPLICATION_RESUMED:
			if _paused_for_focus:
				_paused_for_focus = false
				get_tree().paused = false


## Start: flips the menu away and adds a fresh game. Ignored while a game is running.
func _start_game() -> void:
	if _game or _starting:
		return
	_starting = true
	# Start flips the menu over to a black back before the court appears.
	await _menu.flip_away()
	_menu.hide()
	_menus_idle(false)
	_game = game_scene.instantiate()
	_game.finished.connect(_on_game_finished)
	_game.help_requested.connect(_on_help_requested)
	_game_holder.add_child(_game)
	_starting = false


## The game's ? button: pauses the game and shows How To Play over it.
func _on_help_requested() -> void:
	get_tree().paused = true
	_menu.show_help_from_game()


## Frees the game, then either runs name entry for a top 10 score and shows My Top 10, or goes
## back to the Main Menu. Restarts the music.
func _on_game_finished(final_score: int) -> void:
	get_tree().paused = false
	_paused_for_focus = false
	_game.queue_free()
	_game = null
	if Leaderboard.qualifies(final_score):
		# The leaderboard jingle plays on its own.
		Sfx.stop_music()
		var place: int = Leaderboard.place_for(final_score)
		var player_name: String = await _leaderboard_entry.run(place, final_score)
		Leaderboard.add(player_name, final_score)
		# Slides the keyboard away over the My Top 10 screen.
		_leaderboard_entry.close()
		_menu.show_screen(&"MyLeaderboard")
	else:
		_menu.show_screen(&"Main")
	_menu.show()
	_menus_idle(true)
	Sfx.play_music()


## Leaving: the engine goes back to drawing every frame (it's a setting of the whole app).
func _exit_tree() -> void:
	_menus_idle(false)


## Turns low-processor mode on for the menus (if low_processor_menus) or off.
func _menus_idle(on: bool) -> void:
	OS.low_processor_usage_mode = on and low_processor_menus
