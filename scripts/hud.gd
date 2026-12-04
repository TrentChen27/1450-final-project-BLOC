extends CanvasLayer

signal picked(value)
signal start_requested(count: int)
signal debug_requested(action: String, card: int, player: int, points: int)
var game
var root: Control
var status: Label
var scores: Label
var hands: BoxContainer
var log_text: RichTextLabel
var modal: Control
var prompt_label: Label
var options: VBoxContainer
var pending := false
var debug_panel: VBoxContainer
var debug_buttons: Array[Button] = []
var card_picker: OptionButton
var player_picker: OptionButton
var points_picker: SpinBox
var pause_after: CheckButton
var logs: Array[String] = []
var placement_instruction := ""
static var rotation_choice := 0
var board_ref
var tower_buttons: Array[Button] = []

const ChoiceScene = preload("res://scenes/ui/ChoiceButton.tscn")
const HandScene = preload("res://scenes/ui/PlayerHand.tscn")
const DiscardEntryScene = preload("res://scenes/ui/DiscardEntry.tscn")
const CardScene = preload("res://scenes/ui/CardView.tscn")

func _ready() -> void:
	root = %Root
	status = %Status
	scores = %Scores
	hands = %Hands
	log_text = %EventLog
	modal = $Root/ActionPrompt
	prompt_label = modal.get_node("%PromptLabel")
	options = modal.get_node("%Options")
	debug_panel = %DebugPanel
	card_picker = %CardPicker
	player_picker = %PlayerPicker
	points_picker = %PointsPicker
	pause_after = %PauseAfter
	%Discard.pressed.connect(_show_discard)
	%Restart.pressed.connect(_restart)
	$Root/Results.get_node("%Restart").pressed.connect(_restart)
	$Root/DiscardDialog.confirmed.connect($Root/DiscardDialog.hide)
	$Root/DiscardDialog.canceled.connect($Root/DiscardDialog.hide)
	%DebugToggle.pressed.connect(func():
		%DebugDock.visible = not %DebugDock.visible
		%LogDock.hide())
	%LogToggle.pressed.connect(func():
		%LogDock.visible = not %LogDock.visible
		%DebugDock.hide())
	$Root/DebugDock/Content/Heading/Close.pressed.connect(%DebugDock.hide)
	$Root/LogDock/Content/Heading/Close.pressed.connect(%LogDock.hide)
	$Root/TopBar.hide()
	%ModeBar.hide()
	%CardsDock.hide()
	$Root/PlacementBar.hide()
	%SlowPhysics.toggled.connect(func(value): Engine.time_scale = 0.35 if value else 1.0)
	var catalog = preload("res://scripts/catalog.gd").cards()
	for id in catalog:
		card_picker.add_item("L%02d %s" % [id, catalog[id].name], id)
	for i in range(4):
		player_picker.add_item("P%d" % (i + 1), i)
	for child in debug_panel.get_children():
		if child is Button and child.has_meta("action"):
			var action: String = child.get_meta("action")
			child.pressed.connect(func(): debug_requested.emit(action, card_picker.get_selected_id(), player_picker.get_selected_id(), int(points_picker.value)))
			debug_buttons.append(child)
	$Root/MainMenu.get_node("%Start").pressed.connect(func():
		$Root/MainMenu.get_node("%Home").hide()
		$Root/MainMenu.get_node("%Options").show()
		$Root/MainMenu.get_node("%Back").show())
	$Root/MainMenu.get_node("%Back").pressed.connect(_menu_home)
	$Root/MainMenu.get_node("%HowToPlay").pressed.connect(_show_help)
	$Root/MainMenu.get_node("%Legislation").pressed.connect(_show_legislation)
	$Root/MainMenu.get_node("%Settings").pressed.connect(_show_options)
	$Root/MainMenu.get_node("%Exit").pressed.connect(func(): get_tree().quit())
	%Settings.pressed.connect(_show_options)
	$Root/MenuPage.get_node("%Back").pressed.connect(_close_page)
	$Root/OptionsMenu.get_node("%Close").pressed.connect(_close_options)
	$Root/OptionsMenu.get_node("%RotationMode").item_selected.connect(_set_rotation_mode)
	log_text.text = ""
	scores.text = ""

func _restart() -> void:
	Engine.time_scale = 1.0
	get_tree().reload_current_scene()

func _button(parent: Node, text: String, callback: Callable) -> Button:
	var button = ChoiceScene.instantiate()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(callback)
	parent.add_child(button)
	return button

func ask(question: String, choices: Array):
	if game != null and game.over:
		return null
	pending = true
	prompt_label.text = question
	for child in options.get_children():
		options.remove_child(child)
		child.queue_free()
	for choice in choices:
		var value = choice.id
		var label: String = choice.label.split("\n")[0]
		if label == "Skip voluntary legislation": label = "Continue without a card"
		var button := _button(options, label, func(): choose(value))
		button.focus_mode = Control.FOCUS_ALL
		button.tooltip_text = choice.get("tooltip", choice.label)
	# Card use replaces the hand area; other choices stay beside the player prompt.
	var card_choice := question.contains("Use a card?")
	modal.anchor_left = 1.0 if card_choice else 0.0
	modal.anchor_right = modal.anchor_left
	modal.offset_left = -470.0 if card_choice else 32.0
	modal.offset_right = -20.0 if card_choice else 480.0
	%CardsDock.visible = not card_choice
	modal.show()
	if options.get_child_count() > 0:
		options.get_child(0).grab_focus()
	var answer = await picked
	return answer

func choose(value) -> void:
	if value != null and ($Root/OptionsMenu.visible or $Root/MenuPage.visible):
		return
	if not pending:
		return
	pending = false
	if game != null: %CardsDock.show()
	modal.hide()
	var focused := root.get_viewport().gui_get_focus_owner()
	if focused != null:
		focused.release_focus()
	picked.emit(value)

func setup_menu() -> void:
	# Use the saved menu buttons and text so editor changes survive startup.
	var action_modal = modal
	var action_label = prompt_label
	var action_options = options
	modal = $Root/MainMenu
	prompt_label = modal.get_node("%PromptLabel")
	options = modal.get_node("%Options")
	pending = true
	modal.show()
	for button in options.get_children():
		var count: int = button.get_meta("player_count")
		button.pressed.connect(func(): choose(count))
	var count = await picked
	modal = action_modal
	prompt_label = action_label
	options = action_options
	if count != null:
		$Root/MenuShade.hide()
		$Root/TopBar.show()
		%ModeBar.show()
		%CardsDock.show()
		$Root/PlacementBar.show()
		start_requested.emit(int(count))

func log_event(text: String) -> void:
	logs.append(text)
	if logs.size() > 300:
		logs.pop_front()
	log_text.text = "\n".join(logs)

func refresh() -> void:
	if game == null:
		return
	%Phase.text = "P%d's turn  /  %s  ·  Supply %d  ·  Deck %d" % [game.active + 1, game.phase, game.pool.size(), game.deck.size()]
	var summaries: PackedStringArray = []
	for i in range(game.players.size()):
		summaries.append("P%d   %d pts / %d fallen" % [i + 1, game.board.score(i), game.board.fallen_counts[i]])
	scores.text = "     ·     ".join(summaries)
	for child in hands.get_children():
		hands.remove_child(child)
		child.queue_free()
	for i in range(game.players.size()):
		var hand = HandScene.instantiate()
		hands.add_child(hand)
		hand.get_node("%PlayerLabel").text = "P%d%s" % [i + 1, " / ACTIVE" if i == game.active else ""]
		hand.get_node("%EmptyMessage").visible = game.players[i].hand.is_empty()
		for id in game.players[i].hand:
			var card: Dictionary = game.cards[id]
			var button = CardScene.instantiate()
			button.text = "L%02d %s / %s" % [id, card.name, card.timing]
			button.tooltip_text = card.effect
			button.disabled = true
			hand.get_node("%Cards").add_child(button)
	for button in debug_buttons:
		button.disabled = not game.checkpoint or game.over

func _show_discard() -> void:
	if game == null:
		return
	var dialog: AcceptDialog = $Root/DiscardDialog
	var entries = dialog.get_node("%Entries")
	for child in entries.get_children():
		entries.remove_child(child)
		child.queue_free()
	dialog.get_node("%EmptyMessage").visible = game.discard.is_empty()
	for id in game.discard:
		var card: Dictionary = game.cards[id]
		var entry = DiscardEntryScene.instantiate()
		entry.text = "L%02d %s [%s]\n%s\n" % [id, card.name, card.timing, card.effect]
		entries.add_child(entry)
	dialog.popup_centered()

func show_result(text: String) -> void:
	choose(null)
	modal.hide()
	$Root/DiscardDialog.hide()
	var results = $Root/Results
	results.get_node("%ResultText").text = text
	%DebugDock.hide()
	%LogDock.hide()
	results.show()
	%ModeBar.hide()
	$Root/RotationControls.hide()
	%DropBloc.disabled = true
	results.get_node("%Restart").grab_focus()

func connect_board(board) -> void:
	board_ref = board
	$Root/OptionsMenu.get_node("%RotationMode").select(rotation_choice)
	_set_rotation_mode(rotation_choice)
	%DropView.pressed.connect(func(): board.set_camera_mode("drop"))
	%FreeLook.pressed.connect(func(): board.set_camera_mode("free"))
	%DropBloc.pressed.connect(board.confirm_placement)
	for i in range(4):
		var button: Button = get_node("%%Tower%d" % (i + 1))
		tower_buttons.append(button)
		button.pressed.connect(board.inspect_tower.bind(i))
	$Root/RotationControls.connect_board(board)


func sync_board(board) -> void:
	board.ui_blocked = $Root/OptionsMenu.visible or $Root/MenuPage.visible or $Root/DiscardDialog.visible
	var stage: Rect2 = %BoardArea.get_global_rect()
	if game == null:
		stage = root.get_global_rect()
	if board.view_rect != stage:
		board.view_rect = stage
		board._update_camera()
	if game == null:
		return
	var free_view: bool = board.camera_mode == "free"
	%DropView.set_pressed_no_signal(not free_view)
	%FreeLook.set_pressed_no_signal(free_view)
	for i in range(tower_buttons.size()):
		tower_buttons[i].visible = i < game.players.size()
		tower_buttons[i].disabled = not free_view
		tower_buttons[i].set_pressed_no_signal(i == board.inspected_owner)
	var placing: bool = board.can_manipulate()
	$Root/PlacementBar.visible = not pending and not game.over
	%DropBloc.visible = board.preview != null
	%DropBloc.disabled = not placing or not board.valid_preview
	var controls = $Root/RotationControls
	controls.visible = placing and board.rotation_input_mode == "click" and not %LogDock.visible and not %DebugDock.visible and not pending
	if controls.visible:
		controls.update_for(board, stage)
	if game.over:
		status.text = "Game complete"
		%PlacementHint.text = "Start a new game to play again."
		controls.hide()
	elif free_view:
		status.text = "Inspecting P%d's tower" % (board.inspected_owner + 1)
		%PlacementHint.text = "Drag to orbit · Scroll to zoom · Place bloc to return"
	elif board.settling:
		status.text = "Settling…"
		%PlacementHint.text = "Placement is locked until the pieces stop moving."
	elif placing:
		status.text = placement_instruction
		%PlacementHint.text = "WASD move · R/F height · Drag to orbit" + (" · Q/E Z/X C/V rotate" if board.rotation_input_mode == "keyboard" else "")
	else:
		status.text = "P%d · Follow the prompt to continue" % (game.active + 1)
		%PlacementHint.text = "You can inspect any tower in Free look."

func _menu_home() -> void:
	$Root/MainMenu.get_node("%Home").show()
	$Root/MainMenu.get_node("%Options").hide()
	$Root/MainMenu.get_node("%Back").hide()

func _show_help() -> void:
	_open_page("How to play", "[b]Build your tower. Keep it standing.[/b]\n\nShare the controls and take turns. Select Begin turn, draw a legislation card, then choose whether to use a legal card or continue.\n\n[b]Place a bloc[/b]\nWASD moves across the mat. R raises and F lowers the bloc. Drag the background to orbit; scroll to zoom. Click the curved arrows around the bloc to rotate it. Options lets you choose keyboard rotation instead.\n\nThe ghost shows the first contact below the bloc. It cannot predict whether the bloc will tip or slide. Red means the placement is invalid. Click Drop or press Space to release, then wait for the tower to settle.\n\n[b]Cards and other towers[/b]\nRead held cards by hovering them. Available card actions appear beside your turn prompt. View towers lets you inspect other players without moving your held bloc. Place bloc returns to your placement.\n\n[b]Winning[/b]\nKeep blocs on your tower to score their values. Four or more blocs falling from one tower during a single action ends the game. If the supply runs out, Collapse begins: select a bloc from your tower and place it so part rises above that bloc’s previous top. Among the other players, highest score wins; ties use fewer fallen blocs, then greater tower height.")

func _show_legislation() -> void:
	var lines := PackedStringArray()
	var cards: Dictionary = preload("res://scripts/catalog.gd").cards()
	for id in cards:
		var card: Dictionary = cards[id]
		lines.append("[b]L%02d · %s[/b]\n%s\n%s" % [id, card.name, card.timing.replace("_", " ").capitalize(), card.effect])
	_open_page("Legislation cards", "\n\n".join(lines))

func _open_page(title: String, body: String) -> void:
	$Root/MainMenu.hide()
	$Root/MenuPage.get_node("%Heading").text = title
	$Root/MenuPage.get_node("%Body").text = body
	$Root/MenuPage.get_node("%Body").scroll_to_line(0)
	$Root/ScreenBlocker.show()
	$Root/MenuPage.show()

func _close_page() -> void:
	$Root/MenuPage.hide()
	$Root/ScreenBlocker.hide()
	if game == null: $Root/MainMenu.show()

func _show_options() -> void:
	if game == null: $Root/MainMenu.hide()
	$Root/ScreenBlocker.show()
	$Root/OptionsMenu.show()
	$Root/OptionsMenu.get_node("%RotationMode").grab_focus()
	if board_ref != null:
		board_ref.rotating = false
		board_ref.ui_blocked = true

func _close_options() -> void:
	$Root/OptionsMenu.hide()
	$Root/OptionsMenu.get_node("%RotationMode").release_focus()
	$Root/ScreenBlocker.hide()
	if board_ref != null: board_ref.ui_blocked = false
	if game == null: $Root/MainMenu.show()

func _set_rotation_mode(index: int) -> void:
	rotation_choice = index
	board_ref.rotation_input_mode = "click" if index == 0 else "keyboard"
	$Root/OptionsMenu.get_node("%Hint").text = "Click the curved arrows around the held bloc." if index == 0 else "Q / E · Turn\nZ / X · Tilt forward or back\nC / V · Tilt left or right"
