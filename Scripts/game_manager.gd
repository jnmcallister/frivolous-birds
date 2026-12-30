extends Node2D

enum GameState{
	START_MENU,
	PLAYING,
	GAME_OVER
}

var score: int = 0
var dead_players: int = 0
var game_state: GameState = GameState.START_MENU
var allow_jump_from_start: bool = false # If true, players can press either jump button in the start menu to start the game
var allow_quick_restart: bool = false # If true, pressing space in game over menu will restart the game

var taunts: Array[String] = ["you're not a good person you know", 
"You think you're all clever with your \"i can fly above the obstacles\" nonsense",
"dirty cheater",
"Did you really think I wouldn't think of this?",
"This isn't even increasing your score!",
"loserhead",
"why are you still doing this?",
"oh I get it. you want to see all my dialogue",
"well, it's almost over. it's gonna loop after this one",
"you're not a good person you know",
"You think you're all clever with your \"i'm gonna watch him cycle through his dialogue again\" nonsense",
"stupid idiot",
"alright that's it, i'm decreasing your score",
"monkey brain",
"this dialogue's gonna cycle again for real, and it's gonna keep decreasing your score",
"alright, bye bye!",
"you're not a good person you know",
"just kidding, okay for real this time"]
var current_taunt: int = 0
var decrease_score_taunt: int = 12 # What line of dialogue should the player's score decrease
var decrease_score_amount: int = 9999 # How much should the player's score decrease
var taunt_mode: bool = false # Becomes true when player starts flying above the pipes

var preloaded_scene = preload("res://Scenes/game.tscn")

# Per-run stats (per-player score, alive time, revives). A fresh one is created in start_game().
# It is created here too so it can never be null, even before the game starts.
var run_stats: RunStats = RunStats.new()

# Time freeze FX
var player_first_death_time_freeze: float = 0.12 # Duration of time freeze after player first dies
var player_second_death_time_freeze: float = 0.8 # Duration of time freeze after player second dies
var player_death_time_slowdown: float = 0.05 # How fast should time move during time freeze

# ---- Respawn tuning (editable in the inspector on the GameManager node) ----
@export var heart_delay: float = 3.0 # Seconds after a death before a heart is sent out
@export var respawn_vertical_offset: float = 280.0 # Preferred distance (px) above/below the alive bird. The real distance can be smaller when the floor or ceiling is close, but red is always above green
@export var red_dodge_distance: float = 300.0 # If green is revived closer than this (px) to red, red does a high jump to get out of the way

# Respawn placement safety
const BIRD_HALF_HEIGHT: float = 50.0 # Half of the bird hitbox height (hitbox is 162 x 100)
const RESPAWN_EDGE_MARGIN: float = 40.0 # Extra space kept between a revived bird and the ceiling
# Space kept between the bottom of a revived bird and the floor (px) when there is room.
# Giraffes cannot kill a revived bird (immunity) but the floor can, so it needs room to react.
const RESPAWN_FLOOR_CLEARANCE: float = 150.0
# Smallest vertical distance (px) allowed between the two birds at respawn. This is the
# bird hitbox height, so the hitboxes just touch instead of overlapping.
const MIN_BIRD_GAP: float = 100.0

const PLAYER_1_JUMP_ACTION: String = "jumpP1"
const PLAYER_2_JUMP_ACTION: String = "jumpP2"
const RESTART_ACTION: String = "restart"

# Heart timer (created in code in _ready, so no scene edit is needed)
var heart_timer: Timer
var heart_timer_is_red: bool = true # Color of the player whose death started the heart timer

@onready var top_area: Area2D = $"../Environment/TopArea"
@onready var floor_killzone: Area2D = $"../Environment/Ground/FloorKillzone"
@onready var score_display: Control = $"../UI/ScoreDisplay"
@onready var taunt_label: RichTextLabel = $"../UI/TauntText/TauntLabel"
@onready var taunt_timer: Timer = $"../UI/TauntText/TauntTimer"
@onready var time_freezer: Node = %TimeFreezer
@onready var pipe_spawner: Node2D = %PipeSpawner
@onready var game_over_sound: AudioStreamPlayer = $GameOverSound

# Players (needed to respawn them)
@onready var player_1: player = $"../Players/player1" # Red bird (top)
@onready var player_2: player = $"../Players/player2" # Green bird (bottom)

# Buttons
@onready var start_button: Button = $"../UI/StartMenu/StartButton"
@onready var game_over_button: Button = $"../UI/GameOverMenu/GameOverButton"
@onready var settings_button: Button = $"../UI/StartMenu/SettingsButton"

# Menus
@onready var start_menu: Control = $"../UI/StartMenu"
@onready var game_over_menu: Control = $"../UI/GameOverMenu" # Classic mode game over screen (unchanged)
@onready var normal_game_over_menu: NormalGameOverMenu = $"../UI/NormalGameOverMenu" # Normal mode stats screen
@onready var settings_menu: Control = $"../UI/SettingsMenu"

# Menu things
@onready var game_over_anim_player: AnimationPlayer = $"../UI/GameOverMenu/GameOverAnimPlayer"
@onready var game_over_wait_timer: Timer = $"../UI/GameOverMenu/GameOverWaitTimer"
@onready var version_number_text: Label = $"../UI/StartMenu/VersionNumber"

signal game_start
signal double_speed
signal game_over
signal player_died(is_player_1: bool)
signal player_respawned(is_player_1: bool) # A dead player was brought back (reverts speed, music and FX)

func _ready() -> void:
	# Hide menus
	game_over_menu.hide()
	normal_game_over_menu.hide()
	taunt_label.hide()
	settings_menu.hide()
	
	# Connect signals
	settings_menu.get_node("SettingsBackButton").pressed.connect(_on_settings_back_button_pressed)
	
	# The normal mode retry button restarts the game just like the classic one.
	# get_node is used because the menu's own _ready has not run yet at this point.
	normal_game_over_menu.get_node("RetryButton").pressed.connect(_on_game_over_button_pressed)
	
	# Create the heart timer. When it ends, a heart is sent out on the next double/triple pipe.
	heart_timer = Timer.new()
	heart_timer.one_shot = true
	heart_timer.wait_time = heart_delay
	heart_timer.timeout.connect(_on_heart_timer_timeout)
	add_child(heart_timer)
	
	# Select start button as default
	start_button.grab_focus()
	
	# Set version number
	version_number_text.text = "Version " + ProjectSettings.get_setting("application/config/version")


func _process(delta: float) -> void:
	# Run the stat clocks (alive time of each bird, total time) only while a game is being played
	if game_state == GameState.PLAYING:
		run_stats.tick(delta)


func _input(event: InputEvent) -> void:
	# Start menu hotkeys
	if game_state == GameState.START_MENU:
		
		# Allow player to press either jump button to start the game
		if allow_jump_from_start:
			if event.is_action_pressed(PLAYER_1_JUMP_ACTION) or event.is_action_pressed(PLAYER_2_JUMP_ACTION):
				# Always start NORMAL from this shortcut, so it never depends on
				# the mode left over from a previous run
				GameModeConfig.current_mode = GameModeConfig.GameMode.NORMAL
				start_game()
	
	# Game over screen hotkeys
	if game_state == GameState.GAME_OVER:
		
		# Allow player to press a key to quickly restart
		if allow_quick_restart:
			if event.is_action_pressed(RESTART_ACTION):
				restart_game()


# Called when a bird passes through a pipe gap. body is the bird that crossed.
func on_score_increment(body: Node2D) -> void:
	if !taunt_mode:
		score += 1
		score_display.update_score(score)
		
		# Credit the pipe to the bird that crossed (frozen during taunt mode, like the score)
		if body is player:
			run_stats.add_score(body.is_player_1)


func on_score_decrease(amount: int) -> void:
	score -= amount
	score_display.update_score(score)


# Called when a player dies
# If there is one player left, double the speed of pipes
# Otherwise, end the game
func on_player_died(is_player_1: bool) -> void:
	# Send signal
	player_died.emit(is_player_1)
	
	# Stop this bird's alive clock
	run_stats.on_player_died(is_player_1)
	
	# Check how many players are left
	dead_players += 1
	if dead_players == 1:
		# Double the pipe speed
		double_speed.emit()
		
		# Freeze time
		time_freezer.freeze_time(player_first_death_time_freeze, player_death_time_slowdown)
		
		# NORMAL mode only: after a delay, send out a heart that can revive this player.
		# One heart per death. Classic mode never gets hearts.
		if GameModeConfig.current_mode != GameModeConfig.GameMode.CLASSIC:
			heart_timer_is_red = is_player_1
			heart_timer.wait_time = heart_delay
			heart_timer.start()
		
	elif dead_players == 2:
		
		# End the game
		end_game()
		


# Starts the game using whatever GameModeConfig.current_mode is set to.
# Every caller must set the mode BEFORE calling this, because game_start is
# emitted here and the spawner and players read the mode when they receive it.
func start_game() -> void:
	# Start a fresh set of stats for this run
	run_stats = RunStats.new()
	
	game_start.emit()
	start_menu.hide()
	game_state = GameState.PLAYING


# Call when the game is over
func end_game() -> void:
	# No heart can help anymore, so cancel the timer (the spawner clears hearts on game_over)
	heart_timer.stop()
	
	# Freeze time
	time_freezer.freeze_time(player_second_death_time_freeze, player_death_time_slowdown)
	
	# Play SFX
	game_over_sound.play()
	
	# Show game over menu (after delay)
	game_over_wait_timer.start() # Wait before playing fade in animation and showing menu
	
	# Communicate that it's game over
	game_over.emit()
	game_state = GameState.GAME_OVER


# Heart timer ended: ask the spawner to put a heart on the next double or triple pipe
func _on_heart_timer_timeout() -> void:
	# Only send a heart if exactly one player is still dead and the game is running
	if game_state == GameState.PLAYING and dead_players == 1:
		pipe_spawner.queue_heart(heart_timer_is_red)


# Called when the alive player touches a heart.
# is_red_heart is true if the heart revives the red bird (player 1).
func on_heart_collected(is_red_heart: bool) -> void:
	if game_state != GameState.PLAYING:
		return
	
	# The heart revives the player of its own color. The other player collected it.
	var revived: player = player_1 if is_red_heart else player_2
	var survivor: player = player_2 if is_red_heart else player_1
	
	# Safety check: only revive if exactly this bird is dead and the other is alive
	if not revived.is_dead or survivor.is_dead:
		return
	
	# Restart the revived bird's alive clock and credit the revive to the bird that collected the heart
	run_stats.on_revive(is_red_heart)
	
	# One fewer dead player (goes back to 0, so the next death triggers the speed-up again)
	dead_players -= 1
	
	# Bring the bird back next to the survivor
	var spawn_position: Vector2 = get_respawn_position(is_red_heart, survivor)
	var distance: float = absf(spawn_position.y - survivor.global_position.y)
	revived.respawn(spawn_position)
	
	# Red revived green and the two birds ended up close together:
	# red does a high jump to get out of green's way
	if not is_red_heart and distance < red_dodge_distance:
		survivor.high_jump()
	
	# Remove every giraffe from the world (deferred, because this runs inside a physics callback).
	# The spawner restarts with a fresh pipe, so the revived bird gets some breathing room.
	pipe_spawner.call_deferred("clear_pipes")
	
	# Revert speed, music and death FX (the spawner, music manager and death FX listen to this)
	player_respawned.emit(is_red_heart)


# Chooses where a revived bird appears.
# Red ALWAYS appears above the survivor and green ALWAYS below, so the birds never swap
# order (swapping caused buggy bird-on-bird collisions). If the preferred distance does not
# fit, the distance is shrunk instead of switching sides.
func get_respawn_position(revived_is_red: bool, survivor: player) -> Vector2:
	var survivor_y: float = survivor.global_position.y
	var spawn_y: float
	
	if revived_is_red:
		# Red goes above the survivor (negative y is up in Godot)
		spawn_y = survivor_y - respawn_vertical_offset
		
		# Do not go above the ceiling area
		var ceiling_y: float = top_area.global_position.y + BIRD_HALF_HEIGHT + RESPAWN_EDGE_MARGIN
		spawn_y = maxf(spawn_y, ceiling_y)
		
		# Always stay above the survivor, even if the ceiling made the gap small
		spawn_y = minf(spawn_y, survivor_y - MIN_BIRD_GAP)
	else:
		# Green goes below the survivor
		spawn_y = survivor_y + respawn_vertical_offset
		
		# Keep some room above the floor, because the floor can still kill a revived bird
		var floor_y: float = floor_killzone.global_position.y
		spawn_y = minf(spawn_y, floor_y - BIRD_HALF_HEIGHT - RESPAWN_FLOOR_CLEARANCE)
		
		# Always stay below the survivor, even if the floor made the gap small
		spawn_y = maxf(spawn_y, survivor_y + MIN_BIRD_GAP)
		
		# Last safety: never spawn inside the floor, even if that puts green slightly
		# above a very low red bird (red is then shoved up and jumps, see on_heart_collected)
		spawn_y = minf(spawn_y, floor_y - BIRD_HALF_HEIGHT - 5.0)
	
	return Vector2(survivor.global_position.x, spawn_y)


# START button: the normal game with all new features
func _on_start_button_pressed() -> void:
	GameModeConfig.current_mode = GameModeConfig.GameMode.NORMAL
	start_game()


# CLASSIC button: the frozen original game
func _on_classic_button_pressed() -> void:
	GameModeConfig.current_mode = GameModeConfig.GameMode.CLASSIC
	start_game()


func _on_settings_button_pressed() -> void:
	# Show settings menu only
	settings_menu.show()
	start_menu.hide()
	
	# Focus on back button
	settings_menu.get_node("SettingsBackButton").grab_focus()


func _on_settings_back_button_pressed() -> void:
	# Hide settings menu
	settings_menu.hide()
	start_menu.show()
	
	# Focus on start menu settings button
	settings_button.grab_focus()


func restart_game() -> void:
	
	# Reset time scale
	Engine.time_scale = 1
	
	# Reload scene using preloaded scene
	get_tree().change_scene_to_packed(preloaded_scene)


func _on_game_over_button_pressed() -> void:
	restart_game()


func _on_top_area_cheating_taunt() -> void:
	# Start taunt mode (stop increasing score)
	taunt_mode = true
	
	# Show taunt text
	taunt_label.show()
	taunt_label.text = taunts[current_taunt]
	
	# Start taunt timer (cycles through array)
	taunt_timer.start()


func _on_taunt_timer_timeout() -> void:
	# Show different taunt text
	current_taunt += 1
	if current_taunt >= taunts.size():
		current_taunt = 0 # Reset
	taunt_label.text = taunts[current_taunt]
	
	# Check if the player's score needs to be decreased from cheating for too long
	if current_taunt == decrease_score_taunt:
		on_score_decrease(decrease_score_amount)


func _on_game_over_wait_timer_timeout() -> void:
	# CLASSIC mode keeps the original game over screen exactly as it was
	if GameModeConfig.current_mode == GameModeConfig.GameMode.CLASSIC:
		game_over_menu.show()
		game_over_anim_player.play("fade_in") # Play animation
		game_over_button.grab_focus()
		return
	
	# NORMAL mode: stop the taunt (it would draw over the signs) and hide the live score
	# (the Total sign shows it). The cheating penalty still shows on the Total sign.
	taunt_timer.stop()
	taunt_label.hide()
	score_display.hide()
	
	# Show the stats screen. Total score is game_manager.score, so it includes any taunt penalty.
	normal_game_over_menu.show_results(run_stats, score)
