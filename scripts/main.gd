extends Node3D
var board
var hud
var game

func _ready() -> void:
	Engine.time_scale = 1.0
	board = $Board
	hud = $HUD
	hud.connect_board(board)
	hud.sync_board(board)
	board.instruction.connect(func(text): hud.placement_instruction = text)
	hud.start_requested.connect(_start)
	hud.setup_menu()

func _start(count: int) -> void:
	game = $GameManager
	game.configure(count, board, hud)
	game.run()

func _process(delta: float) -> void:
	if game == null:
		board.animate_menu(delta)
	hud.sync_board(board)
