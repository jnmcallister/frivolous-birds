# Game over screen for NORMAL mode. Shows a grid of signs with the stats of both
# players and the combined totals.
#
# Layout (placed in normal_game_over_menu.tscn):
#   Column 0 = symbols, column 1 = player 1 (red), column 2 = player 2 (green), column 3 = total.
#   Each column is a plain Control that slides up from below the screen.
#
# Sequence:
#   1. Title, dim rectangle and retry button fade in while the columns slide up one after another.
#   2. When the last column has landed, the rows count up one after another (score, time, revives).
#   3. When both player cells of a row are final, the higher one gets bigger text.
#
# Pressing a player's jump key during the count-up skips that player's column.
# Once BOTH players have pressed jump, the total column is skipped too.
#
# Run this scene alone (F6) to preview it with the sample data below.

class_name NormalGameOverMenu
extends Control

# Row indexes (the order the rows count up in)
const ROW_SCORE: int = 0
const ROW_TIME: int = 1
const ROW_REVIVES: int = 2
const ROW_COUNT: int = 3

# Column indexes for the value cells (player columns first, then total)
const COL_P1: int = 0
const COL_P2: int = 1
const COL_TOTAL: int = 2
const COL_COUNT: int = 3

# Size of the area the UI covers in the real game (the 0.4 zoom camera shows 2880x1620)
const VIEW_SIZE: Vector2 = Vector2(2880, 1620)
const PREVIEW_CAMERA_ZOOM: float = 0.4

@export_group("Pop-in")
## How far below its resting spot each column starts (px). Keep this at 1620 or more
## so columns start fully off-screen. Raise it if your backdrop art hangs below the column.
@export var slide_distance: float = 1700.0
## Seconds each column takes to slide up
@export var slide_time: float = 0.3
## Seconds between one column starting and the next
@export var column_delay: float = 0.2

@export_group("Count-up")
## Seconds each row takes to count up (rows run one after another)
@export var count_time: float = 0.6
## Scale of the winning text
@export var winner_text_scale: float = 1.3
## Seconds the winning text takes to grow
@export var winner_grow_time: float = 0.15
## Color of the winning text on the score row
@export var winner_color_score: Color = Color(1.0, 0.85, 0.1)
## Color of the winning text on the time row
@export var winner_color_time: Color = Color(0.2, 0.9, 1.0)
## Color of the winning text on the revives row
@export var winner_color_revives: Color = Color(1.0, 0.45, 0.75)
## How far (degrees) the winning text rotates each way
@export var winner_wobble_degrees: float = 5.0
## Seconds for one full back-and-forth rotation of the winning text
@export var winner_wobble_period: float = 1.2

@export_group("Sound")
## Pitch (in semitones) at the start of each row's sweep. 0 is the file's own pitch, -12 is one octave down.
@export var sweep_start_semitones: float = -12.0
## Pitch (in semitones) at the end of each row's sweep. +12 is one octave up.
@export var sweep_end_semitones: float = 7.0
## Seconds the sweep fades out at the end of each row and fades in at the start of the next one,
## so every row sounds like its own beat. This comes out of the row's time, it does not add any.
@export var sweep_gap_time: float = 0.04
## Volume of the sweep while it plays (dB)
@export var sweep_volume_db: float = -6.0

@export_group("Fade")
## Seconds for the title, dim rectangle and retry button to fade in
@export var fade_time: float = 0.25

@export_group("Preview sample data (only used when this scene is run alone with F6)")
@export var preview_score_p1: int = 23
@export var preview_score_p2: int = 17
@export var preview_time_p1: float = 31.7
@export var preview_time_p2: float = 24.2
@export var preview_revives_p1: int = 1
@export var preview_revives_p2: int = 0
@export var preview_run_time: float = 31.7
@export var preview_total_score: int = 40

@onready var dim_rect: ColorRect = $DimRect
@onready var title: Label = $Title
@onready var retry_button: Button = $RetryButton

# Sounds. Put your audio files on these two nodes in normal_game_over_menu.tscn.
@onready var count_sound: AudioStreamPlayer = $CountSound # Looping tone that sweeps up during each row
@onready var winner_sound: AudioStreamPlayer = $WinnerSound # One-shot when a winning text turns yellow

# The four columns, left to right (symbols, P1, P2, total)
@onready var columns: Array = [$Grid/ColSymbols, $Grid/ColP1, $Grid/ColP2, $Grid/ColTotal]

# Value signs as cell_signs[row][column], using the ROW_ and COL_ constants
@onready var cell_signs: Array = [
	[$Grid/ColP1/Signs/Score, $Grid/ColP2/Signs/Score, $Grid/ColTotal/Signs/Score],
	[$Grid/ColP1/Signs/Time, $Grid/ColP2/Signs/Time, $Grid/ColTotal/Signs/Time],
	[$Grid/ColP1/Signs/Revives, $Grid/ColP2/Signs/Revives, $Grid/ColTotal/Signs/Revives]
]

var rest_positions: Array[Vector2] = [] # Where each column sits when the slide-in is finished
var final_values: Array = [] # Real value of every cell, as final_values[row][column]
var cell_done: Array = [] # True once a cell shows its final value
var row_checked: Array = [] # True once the winner of a row has been handled

var running: bool = false # True from show_results() until everything has finished counting
var elapsed: float = 0.0 # Seconds since show_results()
var pop_in_duration: float = 0.0 # Seconds until the last column has landed
var p1_skipped: bool = false # Player 1 pressed jump during the count-up
var p2_skipped: bool = false # Player 2 pressed jump during the count-up
var sweeping: bool = false # True while the count sound is playing
var sweep_fade_tween: Tween # Fades the count sound out when the count-up ends or is skipped


func _ready() -> void:
	# Remember where each column was placed in the editor
	for column in columns:
		rest_positions.append(column.position)
	
	# If this scene was started on its own (F6), run the preview
	if get_tree().current_scene == self:
		_start_preview()


# Shows the screen and starts the whole sequence.
# stats holds the per-player values. total_score is passed separately because the
# Total score sign shows game_manager.score (which includes the cheating penalty).
func show_results(stats: RunStats, total_score: int) -> void:
	# Real value of every cell. Rows: score, time, revives. Columns: P1, P2, total.
	final_values = [
		[float(stats.score_p1), float(stats.score_p2), float(total_score)],
		[stats.alive_time_p1, stats.alive_time_p2, stats.run_time],
		[float(stats.revives_p1), float(stats.revives_p2), float(stats.revives_p1 + stats.revives_p2)]
	]
	
	# Reset all state so the screen can be shown more than once
	cell_done = []
	for row in ROW_COUNT:
		cell_done.append([false, false, false])
	row_checked = [false, false, false]
	elapsed = 0.0
	p1_skipped = false
	p2_skipped = false
	
	# Silence anything left over from an earlier run of the sequence
	_kill_sweep_fade()
	count_sound.stop()
	sweeping = false
	
	# The pop-in ends when the last column has finished sliding
	pop_in_duration = (columns.size() - 1) * column_delay + slide_time
	
	# Every value cell starts at zero with normal-size text
	for row in ROW_COUNT:
		for col in COL_COUNT:
			var cell: StatSign = cell_signs[row][col]
			cell.reset_text()
			cell.set_text_value(_format_value(row, 0.0))
	
	show()
	
	# Fade in the title, dim rectangle and retry button together
	var fade: Tween = create_tween().set_parallel(true)
	for node: CanvasItem in [dim_rect, title, retry_button]:
		node.modulate.a = 0.0
		fade.tween_property(node, "modulate:a", 1.0, fade_time)
	
	# Slide each column up from below the screen, one after another
	for i in columns.size():
		var column: Control = columns[i]
		column.position = rest_positions[i] + Vector2(0, slide_distance)
		var slide: Tween = create_tween()
		slide.tween_property(column, "position", rest_positions[i], slide_time) \
			.set_delay(i * column_delay).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	
	# Retry works from the very first frame, for keyboard and gamepad too
	retry_button.grab_focus()
	
	running = true


# Listens for the jump keys to skip the count-up
func _input(event: InputEvent) -> void:
	# Presses before the count-up starts are ignored (the pop-in cannot be skipped)
	if not running or elapsed < pop_in_duration:
		return
	
	if event.is_action_pressed("jumpP1"):
		p1_skipped = true
	if event.is_action_pressed("jumpP2"):
		p2_skipped = true


# Drives the count-up. Rows count up one after another, and the three cells of a
# row (P1, P2, total) count up at the same time.
func _process(delta: float) -> void:
	if not running:
		return
	
	elapsed += delta
	
	# Nothing counts until the pop-in has finished
	var count_clock: float = elapsed - pop_in_duration
	if count_clock < 0.0:
		return
	
	# The total column only skips once BOTH players have pressed jump
	var total_skipped: bool = p1_skipped and p2_skipped
	var safe_count_time: float = maxf(count_time, 0.001)
	var all_finished: bool = true
	
	for row in ROW_COUNT:
		# Progress of this row from 0 to 1. Row n starts when row n-1 has finished.
		var row_progress: float = clampf((count_clock - row * safe_count_time) / safe_count_time, 0.0, 1.0)
		
		for col in COL_COUNT:
			if cell_done[row][col]:
				continue
			
			# A skipped column jumps straight to its final value (this row and all later rows)
			var skipped: bool = (col == COL_P1 and p1_skipped) \
				or (col == COL_P2 and p2_skipped) \
				or (col == COL_TOTAL and total_skipped)
			var progress: float = 1.0 if skipped else row_progress
			
			# Ease-out (cubic): starts fast and slows down near the final value
			var eased: float = 1.0 - pow(1.0 - progress, 3.0)
			var cell: StatSign = cell_signs[row][col]
			cell.set_text_value(_format_value(row, final_values[row][col] * eased))
			
			if progress >= 1.0:
				cell_done[row][col] = true
		
		# Once both player cells of this row are final, highlight the winner right away
		if not row_checked[row] and cell_done[row][COL_P1] and cell_done[row][COL_P2]:
			row_checked[row] = true
			_grow_row_winner(row)
		
		# Check whether everything in this row has finished
		if not (row_checked[row] and cell_done[row][COL_TOTAL]):
			all_finished = false
	
	if all_finished:
		# Everything is final (finished normally, or both players skipped), so end the sound
		running = false
		_stop_sweep()
	else:
		_update_sweep(count_clock, safe_count_time)


# Makes the text bigger on the player cell with the higher stat in this row.
# Values are compared the way they are DISPLAYED, so anything that looks tied is a tie.
func _grow_row_winner(row: int) -> void:
	var p1_units: int = _display_units(row, final_values[row][COL_P1])
	var p2_units: int = _display_units(row, final_values[row][COL_P2])
	
	if p1_units > p2_units:
		var winner_p1: StatSign = cell_signs[row][COL_P1]
		winner_p1.highlight_text(winner_text_scale, winner_grow_time, _winner_color(row), winner_wobble_degrees, winner_wobble_period)
		_play_winner_sound()
	elif p2_units > p1_units:
		var winner_p2: StatSign = cell_signs[row][COL_P2]
		winner_p2.highlight_text(winner_text_scale, winner_grow_time, _winner_color(row), winner_wobble_degrees, winner_wobble_period)
		_play_winner_sound()
	# Equal values: neither grows


# Returns the highlight color for the winner of the given row
func _winner_color(row: int) -> Color:
	match row:
		ROW_SCORE:
			return winner_color_score
		ROW_TIME:
			return winner_color_time
		_:
			return winner_color_revives


# Turns a value into the text shown on its sign. Time has one decimal and an "s",
# everything else is a whole number.
func _format_value(row: int, value: float) -> String:
	if row == ROW_TIME:
		return "%.1fs" % (roundi(value * 10.0) / 10.0)
	return str(roundi(value))


# The value as the whole number the player sees (time in tenths of a second).
# Used to decide ties and winners.
func _display_units(row: int, value: float) -> int:
	if row == ROW_TIME:
		return roundi(value * 10.0)
	return roundi(value)


# Plays the one-shot sound for a winning text. If several winners appear in the same
# frame (both players skipped), the player's max_polyphony lets them layer.
func _play_winner_sound() -> void:
	if winner_sound.stream:
		winner_sound.play()


# Drives the looping count sound. Called every frame while the count-up runs.
# Each row gets its own sweep: the pitch follows the same ease-out curve as the numbers,
# then the volume dips at the row boundary so the three rows sound like three beats.
func _update_sweep(count_clock: float, safe_count_time: float) -> void:
	# (The loop is started at the end of this function, once pitch and volume are set)
	
	# Which row is counting, and how far through its time it is
	var active_row: int = clampi(floori(count_clock / safe_count_time), 0, ROW_COUNT - 1)
	var row_time: float = count_clock - active_row * safe_count_time
	var progress: float = clampf(row_time / safe_count_time, 0.0, 1.0)
	
	# Pitch: interpolate in semitones (pitch is logarithmic), then convert to a pitch scale
	var eased: float = 1.0 - pow(1.0 - progress, 3.0)
	var semitones: float = lerpf(sweep_start_semitones, sweep_end_semitones, eased)
	count_sound.pitch_scale = pow(2.0, semitones / 12.0)
	
	# Volume: fade in at the start of the row and out at the end, which makes the dip between rows
	var safe_gap: float = maxf(sweep_gap_time, 0.001)
	var fade_in: float = clampf(row_time / safe_gap, 0.0, 1.0)
	var fade_out: float = clampf((safe_count_time - row_time) / safe_gap, 0.0, 1.0)
	var gain: float = fade_in * fade_out
	
	# A row whose total is 0 stays silent (the row still takes its normal time)
	if _display_units(active_row, final_values[active_row][COL_TOTAL]) == 0:
		gain = 0.0
	
	count_sound.volume_db = sweep_volume_db + linear_to_db(maxf(gain, 0.0001))
	
	# Start the loop on the first frame of the count-up. This comes after pitch and volume
	# are set, so the sound never starts for a moment at full volume.
	if not sweeping:
		sweeping = true
		_kill_sweep_fade()
		if count_sound.stream:
			count_sound.play()


# Ends the count sound with a very short fade, so stopping (including a skip) never clicks
func _stop_sweep() -> void:
	if not sweeping:
		return
	sweeping = false
	_kill_sweep_fade()
	sweep_fade_tween = create_tween()
	sweep_fade_tween.tween_property(count_sound, "volume_db", -80.0, maxf(sweep_gap_time, 0.01))
	sweep_fade_tween.tween_callback(count_sound.stop)


# Cancels a running sweep fade so it cannot fight a new sound
func _kill_sweep_fade() -> void:
	if sweep_fade_tween and sweep_fade_tween.is_valid():
		sweep_fade_tween.kill()


# Preview mode: runs only when this scene is started alone with F6.
# It fakes the in-game camera and uses the sample data from the inspector.
func _start_preview() -> void:
	# Make this root the same size as the in-game UI area so anchors behave like the real game
	set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	size = VIEW_SIZE
	
	# Camera with the same zoom as the game camera, centered on the UI area
	var preview_camera: Camera2D = Camera2D.new()
	preview_camera.zoom = Vector2(PREVIEW_CAMERA_ZOOM, PREVIEW_CAMERA_ZOOM)
	preview_camera.position = VIEW_SIZE / 2.0
	add_child(preview_camera)
	preview_camera.make_current()
	
	# Retry replays the sequence in preview mode
	retry_button.pressed.connect(get_tree().reload_current_scene)
	
	# Fill sample stats from the exported values
	var stats: RunStats = RunStats.new()
	stats.score_p1 = preview_score_p1
	stats.score_p2 = preview_score_p2
	stats.alive_time_p1 = preview_time_p1
	stats.alive_time_p2 = preview_time_p2
	stats.revives_p1 = preview_revives_p1
	stats.revives_p2 = preview_revives_p2
	stats.run_time = preview_run_time
	
	# Wait one frame so the layout is settled, then play the sequence
	await get_tree().process_frame
	show_results(stats, preview_total_score)
