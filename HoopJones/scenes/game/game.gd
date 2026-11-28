class_name Game
extends Node2D
## One game of Hoop Jones: the controller. Holds references to every part of the game scene,
## runs the game as a state machine (`State`) and scores shots. Main creates it and frees it after
## `finished`.
##
##   GET_READY -> PLAYING -> BETWEEN_ROUNDS -> NEXT_ROUND -> PLAYING -> ... (one PLAYING per round)
##   last round: PLAYING -> LEVEL_END -> LEVEL_COMPLETE -> the next level's GET_READY
##                                    -> WINNER (after the last level) -> FINISHED
##                                    -> GAME_OVER (short of the target) -> FINISHED
##   red X -> Yes: GAME_OVER -> FINISHED, or straight to FINISHED with a top-10 score.
##
## Each state starts in one function (`_start_level`, `_start_round`, `_back_it_up`, `_next_round`,
## `_end_of_level`, `_level_complete`, `_game_over`, `_finish`), which shows what the state shows
## and runs its timer; when the timer is up it starts the next state. A state change ends whatever
## the old state was still waiting for (`_set_state` / `_current`), so a quit or the debug menu
## can leave a state at any moment. The round clock runs in _process, and taps in _input /
## _unhandled_input. HUD buttons baked into the court art: green ? = How To Play (pauses), red X =
## Quit Game.
##
## All rules and timings are Inspector variables on the Game node. The number of levels is the
## length of `points_needed`; the number of rounds is the length of `courts`. Hoop and Ball hold
## their own per-round measurements. Like the original, a shot is judged when the
## ball reaches the rim, from where the ball and the hoop are on screen at that moment
## (ShotRules.shot_for); nothing is predicted. Each player has one ball and can't shoot again
## until it is finished (scored, or a miss gone), as in the original.
##
## The debug_* functions are hooks for autoload/debug_menu.gd (debug builds only); this script
## has no debug input of its own.

## The game is over; Main takes over (leaderboard entry, menus).
signal finished(final_score: int)
## The green ? was pressed; Main shows How To Play over the paused game.
signal help_requested
signal state_changed(new_state: State)
## A ball reached the hoop: how the shot ended and the points scored (0 for a miss). A hook for
## tests and anything else following the shots; nothing in the game itself needs it.
signal shot_landed(result: ShotRules.Shot, points: int)
## A ball reached the rim and was judged, before any bounce or roll-in. `judged` holds the
## shooter's column, the ball's and the rim point's x at that moment, the offset the zones were
## read with and the result (after any debug shot mode). A hook for tests.
signal shot_judged(judged: Dictionary)

## What the game is doing (see the header). Input, the clock and the debug menu read this.
enum State {
	## Before the first level begins.
	STARTING,
	## A level's first round: GET READY for get_ready_time, or until a touch.
	GET_READY,
	## The round clock runs and the players shoot.
	PLAYING,
	## From the buzzer of a round before a level's last: BACK IT UP!, the play_tail, end_round_wait.
	BETWEEN_ROUNDS,
	## The next round's court is in: start_round_time, or until a touch.
	NEXT_ROUND,
	## From the buzzer of a level's last round: TIME'S UP!, the play_tail, end_level_wait.
	LEVEL_END,
	## LEVEL COMPLETE for level_complete_time, then the next level.
	LEVEL_COMPLETE,
	## The same after the last level, with WINNER!; then the game finishes.
	WINNER,
	## GAME OVER (short of the target, or after a quit), then the game finishes.
	GAME_OVER,
	## `finished` has been emitted; Main takes over.
	FINISHED,
}
# The countdown tick timer. Static because, like the original's, it is never
# reset, not even between games.
static var _tick_timer := 0.0

@export_group("Parts")
@export var court: Sprite2D
@export var hoop: Hoop
## Flying balls are added here.
@export var balls: Node2D
@export var players: Array[Player] = []
@export var hud: Hud
@export var get_ready: GetReady
@export var banner: Banner
@export var level_complete: LevelComplete
@export var alert: AlertDialog
@export var ball_scene: PackedScene

@export_group("Levels")
## Total score needed to reach each level, one entry per level (so this also sets the level
## count). Entry 1 is level 1 and is always 0. The original's targets.
@export var points_needed: PackedInt32Array = [
	0, 150, 400, 750, 1100, 1450, 1800, 2150, 2550, 3000,
]
## Hoop speed per level in px/s (entry 1 = level 1). The original's speed setting is
## factor*1000/54 px/s (factor 6 on level 1, one more each level up to 12 on level 7), but on the
## iPhone it really moves 2.3% slower: about 108.5 px/s on level 1 where the setting says 111.1,
## and about 217 px/s from level 7 where factor 12 says 222.2. These are the set speeds times
## 0.977. Levels 8-10 stay at the level 7 speed (factor 12).
@export var hoop_speeds: PackedFloat32Array = [
	108.56, 126.65, 144.74, 162.83, 180.93, 199.02, 217.11, 217.11, 217.11, 217.11,
]


@export_group("Rounds")
## The court picture for each round (entry 1 = round 1). Also sets the round count; `shot_zones`
## and the Hoop/Ball per-round lists need one entry per round too.
@export var courts: Array[Texture2D] = []
## Length of each round in seconds.
@export var round_seconds := 30.0
## Where a shot scores, per round: (left edge, 3-from, 3-to, right edge), in px of
## `ball x - rim x` when the ball reaches the rim (the ball is then on its shooter's column). See
## ShotRules.shot_for. The widths are the original's: a basket needs the ball's column within
## 0.75 * {35, 30, 25} px left of the hoop's centre column, so {26, 22, 18} whole columns, split
## in half between 2 (left half) and 3 (right half), with a 1 px roll-in band where the ball lands
## exactly on the centre column.
@export var shot_zones: Array[Vector4] = [
	Vector4(-9.5, 3.5, 16.5, 17.5),
	Vector4(-8.75, 2.25, 13.25, 14.25),
	Vector4(-5.5, 3.5, 12.5, 13.5),
]

@export_group("Scoring")
@export var two_points := 2
@export var three_points := 3
## Every basket once the streak is past `bonus_after`. The board lights up.
@export var bonus_points := 5
## Baskets in a row after a miss before the bonus starts: the next one scores `bonus_points`.
@export var bonus_after := 3
## The same at the start of a round, one more: in the original a round opens with four normal
## baskets in a row before the first bonus, but only three are needed after a miss.
@export var bonus_after_round_start := 4
## The countdown tick: a timer that is never reset and only runs during play (and the play_tail
## after it) ticks every tick_interval (1000 ms) while the round clock shows countdown_ticks s or
## less but isn't 0. A round's play lasts
## round_seconds + play_tail = 31.5 s, so the ticks shift by half a second from one round to the
## next: the last tick comes 1.0 or 0.5 s before the buzzer.
@export var countdown_ticks := 5.0
@export var tick_interval := 1.0

@export_group("HUD buttons")
## Tap areas of the round buttons baked into the court art, in 480x320 coordinates: 26x26, as in
## the original. The green ? opens How To Play at any point of a game except GAME OVER, and the red
## X asks to quit only while a round is being played, its play_tail included.
@export var help_button_area := Rect2(4, 3, 26, 26)
@export var quit_button_area := Rect2(450, 3, 26, 26)

@export_group("Timing")
@export_subgroup("Throws")
## Seconds between players ticks. The original steps all four players' throws together on one
## 40 ms timer (Player.step()). It starts when a game starts, runs only during play (and the
## play_tail after it) and is never restarted, not by a round or a tap, so a throw starts
## 0-40 ms after its tap.
@export var players_tick := 0.04
@export_subgroup("Balls")
## Every ball in the air moves together on one shared clock, as in the original: an update every
## Ball.update_times (40 / 35 / 30 ms by round), all balls at once, after the hoop has moved and
## before the throws step. Every launch sets it back to this many seconds (40 ms even in rounds 2
## and 3, as the original does), so it also delays the next update of every ball already in the
## air.
@export var ball_tick_at_launch := 0.04
@export_subgroup("The original's state timers")
## Every pause between rounds and levels, the original's (seconds). T is the moment the round
## clock reaches 0 (the buzzer).
## Play goes on this long after T: balls in the air finish, the hoop keeps moving, no new shots.
@export var play_tail := 1.5
## Then the game waits this long before the next round's BACK IT UP court change ...
@export var end_round_wait := 0.1
## ... or this long after the last round, before LEVEL COMPLETE / WINNER! or GAME OVER.
@export var end_level_wait := 3.0
## Before rounds 2 and 3: from the court change to play. A touch ends it.
@export var start_round_time := 4.0
## Before round 1, GET READY.
@export var get_ready_time := 5.0
## LEVEL COMPLETE / WINNER!
@export var level_complete_time := 4.0
## GAME OVER.
@export var game_over_time := 5.0
@export_subgroup("Quit")
## After Quit -> Yes: the panel starts this long after Yes, and the game ends this long after
## Yes.
@export var quit_game_over_delay := 0.3
@export var quit_game_over_hold := 5.0

## The game's clock (GameClock): game time and the states' waits. Added as a child in _ready.
var clock := GameClock.new()
## Debug: shots staged on demand (the debug menu's Shot setting).
var staging := ShotStaging.new()
## Debug: the round clock doesn't count down.
var freeze_timer := false
var level := 1
var round_number := 1
var score := 0
var streak := 0
## How many baskets in a row the current streak needs before the bonus: bonus_after_round_start
## until the first miss of a round, then bonus_after. Set at the start of every level and round.
var bonus_needed := 0
## The current state. Set it with _set_state(), which also ends what the old state was waiting for.
var state := State.STARTING:
	set(value):
		if state != value:
			state = value
			state_changed.emit(value)

var _time_left := 0.0
var _in_play_tail := false
var _players_tick_left := 0.0  # seconds to the next players tick; 0 = due on the first play frame
var _ball_tick_left := 0.0  # seconds to the next ball update
var _ball_ticks := PackedFloat32Array()  # Ball.update_times, read once from ball_scene
var _state_serial := 0  # goes up with every _set_state(); see _current()
var _skip_next_round := false  # a touch has ended NEXT_ROUND; play starts on the next frame


## Starts the game when the scene loads: hooks up the players and runs the level sequence.
func _ready() -> void:
	add_to_group(&"game")  # how the debug menu finds the running game
	clock.name = "Clock"
	add_child(clock)
	var template: Ball = ball_scene.instantiate()
	_ball_ticks = template.update_times
	template.free()
	_check_setup()
	for player in players:
		player.ball_released.connect(_on_ball_released)
	_set_shooting(false)
	_start_game()


## Every frame: advances the game clock, ticks the countdown and runs the round clock; when it
## reaches 0, plays the buzzer and moves on to BETWEEN_ROUNDS or, after a level's last round,
## LEVEL_END.
func _process(delta: float) -> void:
	if state == State.PLAYING or _in_play_tail:
		_tick(delta)
		_step_balls(delta)
		_step_players(delta)
	if state != State.PLAYING:
		return
	if not freeze_timer:
		_time_left = maxf(_time_left - delta, 0.0)
	# floor: the original shows 29 the moment play starts and 00 for the last second.
	hud.set_time_left(floori(_time_left))
	# Within GameClock.EPSILON: 1800 frames of 1/60 s are 30 s, even when they add up to a hair
	# less.
	if _time_left <= GameClock.EPSILON:
		var last_round := round_number >= round_count()
		var serial := _set_state(State.LEVEL_END if last_round else State.BETWEEN_ROUNDS)
		_set_shooting(false)
		Sfx.play(&"buzzer")
		# The round's end counts from the start of this frame: as in the original, the frame that
		# sounds the buzzer already counts towards the play tail.
		var t0 := clock.now() - delta
		if last_round:
			_end_of_level(serial, t0)
		else:
			_back_it_up(serial, t0)


## Taps on the baked-in red X and green ?: the quit dialog or How To Play, when each is open (see
## help_button_area). Taken here, before the overlays see the touch, so a tap on ? during GET READY
## or BACK IT UP doesn't also cut it short.
func _input(event: InputEvent) -> void:
	var pos := _input_tap(event)
	if quit_button_area.has_point(pos) and _can_quit():
		get_viewport().set_input_as_handled()
		_ask_quit()
	elif help_button_area.has_point(pos) and _can_help():
		get_viewport().set_input_as_handled()
		help_requested.emit()


## In NEXT_ROUND a touch cuts BACK IT UP short: the stopwatch and text go at once and play starts
## on the next frame.
func _unhandled_input(event: InputEvent) -> void:
	var touch := event as InputEventScreenTouch
	if state == State.NEXT_ROUND and not _skip_next_round and touch and touch.pressed:
		# The touch only ends BACK IT UP; it doesn't also shoot.
		get_viewport().set_input_as_handled()
		_skip_next_round = true
		banner.cut()


## Number of levels (one per entry in points_needed).
func level_count() -> int:
	return points_needed.size()


## Number of rounds per level (one per entry in courts).
func round_count() -> int:
	return courts.size()


## Hoop speed for a level, px/s. There is no level past the last: the original stops after
## level 10, and the debug menu clamps to the levels there are.
func speed_for_level(lvl: int) -> float:
	return hoop_speeds[lvl - 1]


## Seconds left on the round clock.
func time_left() -> float:
	return _time_left


## True while a round is in play (the clock is running and players can shoot).
func is_playing() -> bool:
	return state == State.PLAYING


## Debug menu hook; the setters keep the HUD, court and hoop in step.
func debug_set_level(value: int) -> void:
	level = clampi(value, 1, level_count())
	_show_level()
	hoop.speed = speed_for_level(level)


## Debug menu hook: jumps to a round (clamped), swapping the court and hoop.
func debug_set_round(value: int) -> void:
	round_number = clampi(value, 1, round_count())
	_apply_round()


## Debug menu hook: sets the score (never below 0) and shows it on the HUD.
func debug_set_score(value: int) -> void:
	score = maxi(value, 0)
	hud.set_score(score)


## Debug menu hook: sets the round clock, clamped to 0..round_seconds.
func debug_set_time_left(value: float) -> void:
	_time_left = clampf(value, 0.0, round_seconds)
	if is_playing():
		hud.set_time_left(floori(_time_left))


## Debug menu hook: sets the basket streak and lights the board if it is past the bonus.
func debug_set_streak(value: int) -> void:
	streak = maxi(value, 0)
	hoop.bonus = streak > bonus_needed


## Replay hook: seconds until the next players tick. The original's tick phase can't be known
## from a video, so a replay of a recorded game sets each round's fitted phase as play starts.
func debug_set_players_tick(seconds: float) -> void:
	_players_tick_left = seconds


## Ends the current round now (buzzer, then BACK IT UP or TIME'S UP as usual).
func debug_end_round() -> void:
	if is_playing():
		# Also ends a frozen clock: _process checks for 0 every frame.
		_time_left = 0.0


## Straight to Main (leaderboard entry or menu) with the current score.
func debug_end_game() -> void:
	_set_shooting(false)
	_finish()


## The game begins: score and HUD reset, then level 1's GET_READY.
func _start_game() -> void:
	level = 1
	score = 0
	hud.set_score(score)
	var best: Dictionary = Leaderboard.best()
	hud.set_hi_score(best.name, best.score)
	# A new game shows the full time; later round starts show 00.
	hud.set_time_left(int(round_seconds))
	_start_level()


## GET_READY: a level begins on round 1's court with the hoop centred and still, and "N NEEDED
## FOR LEVEL M" over GET READY. Play starts get_ready_time later, or on the frame after a touch.
func _start_level() -> void:
	streak = 0
	bonus_needed = bonus_after_round_start
	hoop.clear_basket()
	round_number = 1
	var t0 := clock.now()
	_apply_round()
	_show_level()
	hoop.speed = speed_for_level(level)
	hoop.moving = false
	hoop.reset_to_centre()
	var serial := _set_state(State.GET_READY)
	# Every round starts with grunt1, and round 1 adds the crowd's cheers.
	Sfx.play(&"grunt")
	Sfx.play(&"cheers")
	get_ready.play(_needed_line())
	while not get_ready.skipped and not clock.reached(t0 + get_ready_time):
		await clock.frame_started
		if not _current(serial):
			return
	if get_ready.skipped:
		# As in the original, the touch ends the wait and play (and GET READY going) comes with
		# the next frame.
		await clock.frame_started
		if not _current(serial):
			return
	get_ready.clear()
	_start_round()


## PLAYING: a round starts (full clock, balls handed out, whistle). _process runs the clock and
## ends the round.
func _start_round() -> void:
	_time_left = round_seconds
	# Every throw counter back to 0 at the round start, as the original does.
	_reset_players()
	_set_state(State.PLAYING)
	hoop.moving = true
	hoop.animating = true
	for player in players:
		player.give_ball()
	_set_shooting(true)
	# The original shows one second less the moment play starts (30 s round -> 29).
	hud.set_time_left(ceili(_time_left) - 1)
	Sfx.play(&"whistle")


## The countdown tick: runs on its own timer, which carries over between rounds and games.
func _tick(delta: float) -> void:
	_tick_timer -= delta
	if _tick_timer <= 0.0:
		if _time_left <= countdown_ticks and _time_left > 0.0:
			Sfx.play(&"tick")
		_tick_timer += tick_interval


## The shared ball clock: every ball in the air takes one update together (Ball.step()). Runs
## during play and the play_tail, after the hoop has moved this frame (Hoop runs first) and before
## the throws, in the original's order. One update per frame at most.
func _step_balls(delta: float) -> void:
	_ball_tick_left -= delta
	if _ball_tick_left <= 0.0:
		_ball_tick_left += _ball_ticks[mini(round_number, _ball_ticks.size()) - 1]
		for ball in balls.get_children():
			if ball is Ball:
				ball.step()


## The players tick: steps every player's throw together every players_tick, on a timer that
## carries over between rounds and only runs during play and the play_tail (like the original's,
## which also steps the players last, after the hoop and the balls). One step per frame at most.
func _step_players(delta: float) -> void:
	_players_tick_left -= delta
	if _players_tick_left <= 0.0:
		_players_tick_left += players_tick
		for player in players:
			player.step()


## Every player back to the idle pose with its throw counter at 0.
func _reset_players() -> void:
	for player in players:
		player.reset_throw()


## BETWEEN_ROUNDS, from the buzzer of a round before the last (it has just played; `t0` is the
## start of its frame). The stopwatch and BACK IT UP! run on their own (Banner); play goes on for
## play_tail; then, end_round_wait later, NEXT_ROUND.
func _back_it_up(serial: int, t0: float) -> void:
	# With the buzzer, in the same frame.
	Sfx.play(&"end_round")
	banner.show_text(tr("BACK IT UP!"))
	await _run_play_tail(t0)
	if not _current(serial):
		return  # a quit during the play tail
	var t_start := t0 + play_tail + end_round_wait
	await clock.wait_until(t_start, 0.0)
	if _current(serial):
		_next_round(t_start)


## NEXT_ROUND: the next round's court comes in with the hoop centred and still, and play starts
## start_round_time after `t_start`, or on the frame after a touch. Before the court change, and
## during TIME'S UP, touches do nothing.
func _next_round(t_start: float) -> void:
	# A throw cut off by the end of play has stood frozen since; the original puts every player
	# back in the idle pose as it leaves its EndRound state.
	_reset_players()
	round_number = mini(round_number + 1, round_count())
	_apply_round()
	hoop.moving = false
	hoop.reset_to_centre()
	# A bonus streak ends with the round (the board is plain at the start of the next one).
	streak = 0
	bonus_needed = bonus_after_round_start
	hoop.clear_basket()
	Sfx.play(&"grunt")  # every round starts with it
	_skip_next_round = false
	var serial := _set_state(State.NEXT_ROUND)
	while not _skip_next_round and not clock.reached(t_start + start_round_time):
		await clock.frame_started
		if not _current(serial):
			return
	if _skip_next_round:
		# The touch has already cut BACK IT UP; play starts with the next frame, as in the original.
		await clock.frame_started
		if not _current(serial):
			return
	_start_round()


## LEVEL_END, from the buzzer of a level's last round (`t0` is the start of its frame). TIME'S UP!
## runs on its own (Banner) while play goes on for play_tail; then, end_level_wait later,
## LEVEL_COMPLETE (WINNER after the last level) or GAME_OVER. The 3GS also stopped for a moment wherever it loaded art; that's the old
## hardware, not the game, so it isn't recreated.
func _end_of_level(serial: int, t0: float) -> void:
	# The final level has no target: finishing it is always a win. WINNER! is the LEVEL COMPLETE
	# reveal with the other words.
	var last := level == level_count()
	var passed := last or score >= _needed_for(level + 1)
	# endrnd plays with the buzzer only when the score falls short.
	if not passed:
		Sfx.play(&"end_round")
	banner.show_text(tr("TIME'S UP!"))
	await _run_play_tail(t0)
	if not _current(serial):
		return  # a quit during the play tail
	var t_state := t0 + play_tail + end_level_wait
	await clock.wait_until(t_state, 0.0)
	if not _current(serial):
		return
	_reset_players()  # as in _next_round: leaving EndRound puts every player back to idle
	if passed:
		_level_complete(t_state, last)
	else:
		_game_over(t_state)


## LEVEL_COMPLETE, or WINNER after the last level (the same reveal with WINNER!), from `t_state`
## for level_complete_time; then the next level's GET_READY, or the end of the game.
func _level_complete(t_state: float, last: bool) -> void:
	var serial := _set_state(State.WINNER if last else State.LEVEL_COMPLETE)
	Sfx.play(&"win")
	level_complete.show_complete(tr("WINNER!") if last else "")
	await clock.wait_until(t_state, level_complete_time)
	if not _current(serial):
		return
	if last:
		_finish()
	else:
		level += 1
		_start_level()


## GAME_OVER below the target, from `t_state` for game_over_time; then the game ends.
func _game_over(t_state: float) -> void:
	var serial := _set_state(State.GAME_OVER)
	Sfx.play(&"lose")
	get_ready.show_game_over(_needed_line())
	await clock.wait_until(t_state, game_over_time)
	if _current(serial):
		_finish()


## FINISHED: emits `finished` with the score, once. Safe to call twice.
func _finish() -> void:
	if state == State.FINISHED:
		return
	_set_state(State.FINISHED)
	finished.emit(score)


## Red X: "Quit Game / Are you sure?" with the game paused. On Yes the original leaves play at
## once: a score that makes the top 10 goes straight to name entry (FINISHED), with no GAME OVER;
## any other shows GAME OVER (its panel quit_game_over_delay after Yes), and the game ends
## quit_game_over_hold after Yes.
func _ask_quit() -> void:
	get_tree().paused = true
	var yes: bool = await alert.ask(tr("Quit Game"), tr("Are you sure?"), tr("No"), tr("Yes"))
	get_tree().paused = false
	if not yes:
		return
	_stop_play()
	if Leaderboard.qualifies(score):
		_finish()  # Main runs the name entry
		return
	var t0 := clock.now()
	var serial := _set_state(State.GAME_OVER)
	Sfx.play(&"lose")
	await clock.wait(quit_game_over_delay)
	if not _current(serial):
		return
	get_ready.show_game_over(_needed_line())
	await clock.wait_until(t0, quit_game_over_hold)
	if _current(serial):
		_finish()


## Changes state and returns its serial number; whatever the old state was still waiting for
## sees with _current() that it's over and stops.
func _set_state(new_state: State) -> int:
	_state_serial += 1
	state = new_state
	return _state_serial


## True while the state that _set_state() numbered `serial` is still the current one.
func _current(serial: int) -> bool:
	return serial == _state_serial


## Stops play where it is, as the original does when it leaves its Play state early: it moves the
## balls, the throws and the hoop only in Play, so a ball in the air is never judged and scores
## nothing.
func _stop_play() -> void:
	_set_shooting(false)
	_in_play_tail = false  # a quit during the play tail ends it too
	hoop.moving = false
	hoop.animating = false
	# A disabled node's tweens and animations stop with it.
	balls.process_mode = Node.PROCESS_MODE_DISABLED
	for player in players:
		player.process_mode = Node.PROCESS_MODE_DISABLED


## Where a touch press landed in game coordinates, or (-1, -1) if `event` isn't one.
func _input_tap(event: InputEvent) -> Vector2:
	var touch := event as InputEventScreenTouch
	if touch and touch.pressed:
		return get_global_transform_with_canvas().affine_inverse() * touch.position
	return Vector2(-1, -1)


## A player let go of its ball: spawns the flying ball and launches it from the player's
## column. In a FORCE_* / CYCLE debug mode it may first move the hoop under the shot.
func _on_ball_released(player: Player) -> void:
	var ball: Ball = ball_scene.instantiate()
	var column: float = player.position.x
	var forced := {}
	if staging.stages_outcome():
		# A FORCE_* / CYCLE mode: stage a specific outcome. Except for an airball (which falls
		# nowhere near the rim), stop the hoop where the ball will come down at the staged
		# offset so the bounce/roll/swish plays right there.
		forced = staging.next_outcome(ShotRules.centre_column(shot_zones[round_number - 1]))
		if forced.align:
			hoop.moving = false
			var span := get_viewport_rect().size.x
			var rim_x: float = column - forced.offset
			var x := hoop.position.x + rim_x - hoop.rim_point().x
			hoop.position.x = clampf(x, 40.0, span - 40.0)
	balls.add_child(ball)
	ball.arrived.connect(_on_ball_arrived.bind(ball, player, forced))
	# The release point lets the flying ball ease out of the throw (no pop at the handover).
	ball.launch(column, round_number, player.release_point(), ball_tick_at_launch)
	# The launch restarts the shared ball clock for every ball in the air.
	_ball_tick_left = ball_tick_at_launch


## The ball has reached the rim: judge it now, from where it and the hoop are (as the original
## does on the ball's rim frame), then score it or bounce it out.
func _on_ball_arrived(ball: Ball, player: Player, forced: Dictionary) -> void:
	var offset: float = ball.position.x - hoop.rim_point().x
	var result := staging.nudged(
			ShotRules.shot_for(offset / staging.zone_scale, shot_zones[round_number - 1]))
	if not forced.is_empty():
		result = forced.result
		if not forced.align:
			# The staged airball: as if it came down far from the rim.
			offset = forced.offset
	staging.last_shot = "%+.1f px  %s" % [offset, ShotRules.Shot.keys()[result]]
	shot_judged.emit({
		column = player.position.x,
		ball_x = ball.position.x,
		rim_x = hoop.rim_point().x,
		offset = offset,
		result = result,
	})
	if result == ShotRules.Shot.MISS:
		var miss := ShotRules.miss_for(offset, shot_zones[round_number - 1], hoop.width())
		streak = 0
		bonus_needed = bonus_after
		hoop.miss()  # a lit board goes off
		# The original grunts on every miss and adds a rim sound only when the ball
		# hits the rim: rimout1 off the right, rimout2 off the left. An airball only grunts.
		if miss == ShotRules.Miss.RIGHT:
			Sfx.play(&"rim_out_1")
		elif miss == ShotRules.Miss.LEFT:
			Sfx.play(&"rim_out_2")
		Sfx.play(&"grunt")
		shot_landed.emit(result, 0)
		if miss == ShotRules.Miss.AIRBALL:
			await ball.fall_past()
		else:
			var side: Ball.Bounce = Ball.Bounce.LEFT
			if miss == ShotRules.Miss.RIGHT:
				side = Ball.Bounce.RIGHT
			await ball.bounce(side, hoop)
		# The original frees the ball the moment the miss is gone.
		player.give_ball()
		return
	if result == ShotRules.Shot.ROLL_IN:
		# A bounce-in plays two rim sounds in the original: one as the ball catches the rim here
		# (the physical rim-in), and the scoring one below. Clean swishes never touch the rim.
		Sfx.play(&"rim_in")
		await ball.bounce(Ball.Bounce.ROLL_IN, hoop)
	# The hoop's swish frames include the ball from here on.
	ball.queue_free()
	# The original frees the ball the moment the basket is decided.
	player.give_ball()
	streak += 1
	var basket := ShotRules.basket_for(result, streak, bonus_needed)
	# Scoring reaction as the ball drops in: bonus -> thunder (no "NICE"), a 3 -> swish, a 2
	# (including a roll-in) -> rim_in. A roll-in also played a rim_in at contact above.
	if basket == ShotRules.Basket.BONUS:
		Sfx.play(&"lightning")
		# Before the swish, so the ball-over-rim overlay shows.
		hoop.bonus = true
	else:
		Sfx.play(&"rim_in" if basket == ShotRules.Basket.TWO else &"swish")
	var points := _points_for(basket)
	score += points
	hud.set_score(score)
	hoop.play_swish()
	hoop.show_points(points, basket)
	shot_landed.emit(result, points)


## Points a basket of this kind scores.
func _points_for(basket: ShotRules.Basket) -> int:
	match basket:
		ShotRules.Basket.BONUS:
			return bonus_points
		ShotRules.Basket.THREE:
			return three_points
	return two_points


## Reports Inspector settings that don't line up, so a missing entry is a clear error rather
## than an index crash halfway through a game.
func _check_setup() -> void:
	if points_needed.is_empty() or courts.is_empty():
		push_error("Game: points_needed and courts each need at least one entry.")
	if hoop_speeds.size() != level_count():
		push_error("Game: hoop_speeds has %d entries but there are %d levels (points_needed)."
				% [hoop_speeds.size(), level_count()])
	if shot_zones.size() != round_count():
		push_error("Game: shot_zones has %d entries but there are %d rounds (courts)."
				% [shot_zones.size(), round_count()])
	hoop.check_rounds(round_count())


## Total score needed to reach level `lvl`; 0 past the last level.
func _needed_for(lvl: int) -> int:
	if lvl <= level_count():
		return points_needed[lvl - 1]
	return 0


## Shows the current round's court and tells the hoop which round it is.
func _apply_round() -> void:
	court.texture = courts[round_number - 1]
	hoop.round_number = round_number


## HUD level label: "Final Level" on the last level, "Level N" otherwise (as the original does).
func _show_level() -> void:
	if level == level_count():
		hud.set_final_level()
	else:
		hud.set_level(level)


## The red X works while a round is being played, its play_tail included.
func _can_quit() -> bool:
	return state == State.PLAYING or _in_play_tail


## The green ? works from GET READY to the end of LEVEL COMPLETE or WINNER!, between rounds too, but
## not during GAME OVER or once the game has finished.
func _can_help() -> bool:
	return state not in [State.STARTING, State.GAME_OVER, State.FINISHED]


## Lets every player shoot, or stops them.
func _set_shooting(enabled: bool) -> void:
	for player in players:
		player.can_shoot = enabled


## The line above GET READY. Strings from the original's Localizable.strings.
func _needed_line() -> String:
	if level >= level_count():
		return tr("FINAL LEVEL")
	var next := level + 1
	if next == level_count():
		return tr("%d NEEDED FOR FINAL LEVEL") % _needed_for(next)
	return tr("%d NEEDED FOR LEVEL %d") % [_needed_for(next), next]


## Play's last play_tail seconds after the clock reached 0: the hoop keeps moving (and the
## countdown tick timer keeps running) until the original leaves its Play state.
func _run_play_tail(t0: float) -> void:
	_in_play_tail = true
	await clock.wait_until(t0, play_tail)
	_in_play_tail = false
	hoop.moving = false
	hoop.animating = false

