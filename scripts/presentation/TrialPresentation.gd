class_name TrialPresentation
extends CanvasLayer
## Player-facing menu, lobby, lifecycle presentation, and in-Experiment HUD.
## Domain services remain authoritative; this layer only submits validated
## choices and acknowledges presentation boundaries.

const SCREEN_MAIN_MENU := &"main_menu"
const SCREEN_VERB_SELECTION := &"verb_selection"
const SCREEN_PAIR_DRAFT := &"pair_draft"
const SCREEN_EXPERIMENT_BRIEF := &"experiment_brief"
const SCREEN_HUD := &"hud"
const SCREEN_RESULT := &"result_announcement"
const SCREEN_THEMATIC_MOMENT := &"thematic_moment"
const SCREEN_COMPLETE := &"trial_complete"
const VERB_SELECTION_SECONDS: float = 30.0
const RESEARCHER_LINES: ResearcherScript = preload("res://resources/narrative/researcher.tres")
const RESEARCHER_CAPTION_SECONDS: float = 7.0
const COLOUR_RESEARCHER := Color("f4c95d")
const COLOUR_STABLE := Color("4fc9e0")
const COLOUR_WARNING := Color("f2a93b")
const COLOUR_CRITICAL := Color("ff6f61")
const COLOUR_READY := Color("69c779")
const HUD_TOP_FONT_SIZE: int = 16
const HUD_DETAIL_FONT_SIZE: int = 13
## The Round banner clears the compact HUD, or sits near the top edge when
## the HUD is hidden so the centre of a Drop stays unobstructed.
const BANNER_TOP_WITHOUT_HUD: float = 18.0
const BANNER_TOP_WITH_HUD: float = 96.0

const VERB_DESCRIPTIONS := {
	Enums.VerbType.BURN: "Hit nearby targets",
	Enums.VerbType.SHIELD: "Block incoming damage",
	Enums.VerbType.GROW: "Double your punch strength",
	Enums.VerbType.STRETCH: "Lunge forward",
	Enums.VerbType.ROLL: "Boost your movement speed",
	Enums.VerbType.JUMP: "Leap higher",
	Enums.VerbType.BOUNCE: "Rebound on three landings",
	Enums.VerbType.FREEZE: "Slow nearby Residuals",
	Enums.VerbType.REWIND: "Return to an earlier position",
}

var current_screen: StringName = SCREEN_MAIN_MENU
var game: Node = null

var backdrop: ColorRect
var panel: PanelContainer
var content: VBoxContainer
var content_scroll: ScrollContainer
var banner_panel: PanelContainer
var banner_label: Label
var hud_panel: PanelContainer
var phase_label: Label
var identity_label: Label
var objective_label: Label
var stability_label: Label
var cooldown_label: Label
var score_label: Label
var stability_bar: ProgressBar
var cooldown_bar: ProgressBar
var critical_label: Label
var diagnostics_strip: Button
var diagnostics_backdrop: ColorRect
var diagnostics_panel: PanelContainer
var diagnostics_text: TextEdit
var diagnostics_status: Label
var address_edit: LineEdit
var port_spin: SpinBox
var selection_timer_label: Label
var researcher_caption: PanelContainer
var researcher_caption_label: Label
var _readout_refresh_in := 0.0
var _banner_timer: float = 0.0
var _caption_timer: float = 0.0
var _selection_deadline_msec: int = -1


func _ready() -> void:
	layer = 20
	game = get_parent()
	_build_shell()
	_connect_signals()
	_show_main_menu()


func _process(delta: float) -> void:
	if _banner_timer > 0.0:
		_banner_timer -= delta
		if _banner_timer <= 0.0:
			banner_panel.hide()
	if _caption_timer > 0.0:
		_caption_timer -= delta
		if _caption_timer <= 0.0:
			researcher_caption.hide()
	_readout_refresh_in -= delta
	if _readout_refresh_in > 0.0:
		return
	_readout_refresh_in = 0.1
	if current_screen == SCREEN_HUD:
		_refresh_hud()
	elif current_screen == SCREEN_VERB_SELECTION and not LobbyManager.verb_selection_complete():
		_refresh_selection_timer()
	_refresh_diagnostics_strip()
	if diagnostics_panel.visible:
		_refresh_diagnostics_view()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("show_diagnostics"):
		toggle_diagnostics()
		get_viewport().set_input_as_handled()


func _build_shell() -> void:
	backdrop = ColorRect.new()
	backdrop.name = "LifecycleBackdrop"
	# Translucent so the orbiting Compound reads behind every lifecycle screen.
	backdrop.color = Color(0.025, 0.04, 0.065, 0.36)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(backdrop)

	panel = PanelContainer.new()
	panel.name = "LifecyclePanel"
	panel.custom_minimum_size = Vector2(720.0, 600.0)
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.offset_left = -360.0
	panel.offset_top = -300.0
	panel.offset_right = 360.0
	panel.offset_bottom = 300.0
	panel.add_theme_stylebox_override("panel", _panel_style(
			Color(0.055, 0.085, 0.13, 0.98), Color(0.22, 0.72, 0.92), 3))
	add_child(panel)
	# Long rosters and Briefs scroll inside the fixed panel, so every lifecycle
	# screen stays within the viewport.
	content_scroll = ScrollContainer.new()
	content_scroll.name = "ContentScroll"
	content_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(content_scroll)
	content = VBoxContainer.new()
	content.name = "Content"
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 14)
	content_scroll.add_child(content)

	banner_panel = PanelContainer.new()
	banner_panel.name = "RoundBanner"
	banner_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	banner_panel.offset_left = -310.0
	banner_panel.offset_top = BANNER_TOP_WITHOUT_HUD
	banner_panel.offset_right = 310.0
	banner_panel.custom_minimum_size = Vector2(620.0, 0.0)
	banner_panel.add_theme_stylebox_override("panel", _panel_style(
			Color(0.03, 0.05, 0.09, 0.96), Color(0.31, 0.83, 0.98), 2))
	add_child(banner_panel)
	banner_label = Label.new()
	banner_label.name = "BannerText"
	banner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	banner_label.add_theme_font_size_override("font_size", 22)
	banner_label.add_theme_color_override("font_color", Color(0.84, 0.96, 1.0))
	banner_panel.add_child(banner_label)
	banner_panel.hide()

	researcher_caption = PanelContainer.new()
	researcher_caption.name = "ResearcherCaption"
	researcher_caption.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	researcher_caption.offset_left = -360.0
	researcher_caption.offset_right = 360.0
	researcher_caption.offset_top = -150.0
	researcher_caption.offset_bottom = -64.0
	researcher_caption.grow_vertical = Control.GROW_DIRECTION_BEGIN
	researcher_caption.add_theme_stylebox_override("panel", _researcher_style())
	add_child(researcher_caption)
	researcher_caption_label = _researcher_label("")
	researcher_caption.add_child(researcher_caption_label)
	researcher_caption.hide()

	hud_panel = PanelContainer.new()
	hud_panel.name = "ExperimentHUD"
	hud_panel.set_anchors_preset(Control.PRESET_TOP_WIDE)
	hud_panel.offset_left = 14.0
	hud_panel.offset_top = 10.0
	hud_panel.offset_right = -14.0
	hud_panel.custom_minimum_size.y = 0.0
	var hud_style := _panel_style(
			Color(0.025, 0.045, 0.075, 0.86), Color(0.18, 0.54, 0.75), 2)
	hud_style.set_corner_radius_all(8)
	hud_style.content_margin_left = 14.0
	hud_style.content_margin_right = 14.0
	hud_style.content_margin_top = 7.0
	hud_style.content_margin_bottom = 7.0
	hud_panel.add_theme_stylebox_override("panel", hud_style)
	hud_panel.visibility_changed.connect(_place_banner)
	add_child(hud_panel)
	var hud := VBoxContainer.new()
	hud.add_theme_constant_override("separation", 0)
	hud_panel.add_child(hud)
	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 12)
	hud.add_child(top_row)
	phase_label = _hud_label("Phase", HUD_TOP_FONT_SIZE)
	# The phase name yields width first so the live readouts never clip.
	phase_label.clip_text = true
	phase_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	top_row.add_child(phase_label)
	stability_label = _hud_label("Stability", HUD_TOP_FONT_SIZE, false)
	top_row.add_child(stability_label)
	stability_bar = _hud_bar("StabilityBar", 72.0)
	top_row.add_child(stability_bar)
	cooldown_label = _hud_label("Verb Expression", HUD_TOP_FONT_SIZE, false)
	top_row.add_child(cooldown_label)
	cooldown_bar = _hud_bar("CooldownBar", 56.0)
	top_row.add_child(cooldown_bar)
	score_label = _hud_label("Round Score", HUD_TOP_FONT_SIZE, false)
	top_row.add_child(score_label)
	identity_label = _hud_label("Subject", HUD_DETAIL_FONT_SIZE)
	identity_label.add_theme_color_override("font_color", Color(0.62, 0.86, 0.96))
	identity_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	hud.add_child(identity_label)
	critical_label = _hud_label("◆ CRITICAL STABILITY ◆", 15)
	critical_label.add_theme_color_override("font_color", Color(1.0, 0.9, 0.5))
	critical_label.add_theme_color_override("font_outline_color", Color(0.4, 0.02, 0.02))
	critical_label.add_theme_constant_override("outline_size", 5)
	critical_label.hide()
	hud.add_child(critical_label)
	objective_label = _hud_label("Objective", HUD_DETAIL_FONT_SIZE)
	objective_label.add_theme_color_override("font_color", Color(0.80, 0.88, 0.92))
	objective_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hud.add_child(objective_label)
	hud_panel.hide()

	diagnostics_strip = Button.new()
	diagnostics_strip.name = "DiagnosticsStrip"
	diagnostics_strip.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	diagnostics_strip.offset_left = -390.0
	diagnostics_strip.offset_top = -46.0
	diagnostics_strip.offset_right = -18.0
	diagnostics_strip.offset_bottom = -14.0
	diagnostics_strip.add_theme_font_size_override("font_size", 13)
	diagnostics_strip.tooltip_text = "Show the reproducibility summary (F8)."
	diagnostics_strip.pressed.connect(toggle_diagnostics)
	add_child(diagnostics_strip)

	diagnostics_backdrop = ColorRect.new()
	diagnostics_backdrop.name = "DiagnosticsBackdrop"
	diagnostics_backdrop.color = Color(0.01, 0.02, 0.035, 0.78)
	diagnostics_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(diagnostics_backdrop)
	diagnostics_panel = PanelContainer.new()
	diagnostics_panel.name = "DiagnosticsPanel"
	diagnostics_panel.custom_minimum_size = Vector2(720.0, 500.0)
	diagnostics_panel.set_anchors_preset(Control.PRESET_CENTER)
	diagnostics_panel.offset_left = -360.0
	diagnostics_panel.offset_top = -250.0
	diagnostics_panel.offset_right = 360.0
	diagnostics_panel.offset_bottom = 250.0
	diagnostics_panel.add_theme_stylebox_override("panel", _panel_style(
			Color(0.04, 0.065, 0.10, 0.99), Color(0.31, 0.83, 0.98), 3))
	add_child(diagnostics_panel)
	var diagnostics_content := VBoxContainer.new()
	diagnostics_content.add_theme_constant_override("separation", 10)
	diagnostics_panel.add_child(diagnostics_content)
	var diagnostics_heading := Label.new()
	diagnostics_heading.text = "SESSION DIAGNOSTICS"
	diagnostics_heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	diagnostics_heading.add_theme_font_size_override("font_size", 24)
	diagnostics_heading.add_theme_color_override("font_color", Color(0.76, 0.94, 1.0))
	diagnostics_content.add_child(diagnostics_heading)
	diagnostics_text = TextEdit.new()
	diagnostics_text.name = "SessionSummary"
	diagnostics_text.editable = false
	diagnostics_text.custom_minimum_size.y = 340.0
	diagnostics_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	diagnostics_text.add_theme_font_size_override("font_size", 14)
	diagnostics_content.add_child(diagnostics_text)
	diagnostics_status = Label.new()
	diagnostics_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	diagnostics_status.add_theme_font_size_override("font_size", 13)
	diagnostics_content.add_child(diagnostics_status)
	var diagnostics_actions := HBoxContainer.new()
	diagnostics_actions.add_theme_constant_override("separation", 10)
	diagnostics_content.add_child(diagnostics_actions)
	var copy_button := Button.new()
	copy_button.text = "COPY SUMMARY"
	copy_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	copy_button.pressed.connect(_copy_diagnostics)
	diagnostics_actions.add_child(copy_button)
	var close_button := Button.new()
	close_button.text = "CLOSE"
	close_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	close_button.pressed.connect(toggle_diagnostics)
	diagnostics_actions.add_child(close_button)
	diagnostics_backdrop.hide()
	diagnostics_panel.hide()
	_refresh_diagnostics_strip()


func _connect_signals() -> void:
	TrialCoordinator.phase_changed.connect(_on_phase_changed)
	TrialCoordinator.round_result_announced.connect(_on_round_result_announced)
	TrialCoordinator.trial_completed.connect(_on_trial_completed)
	RoundManager.round_banner_requested.connect(_on_banner_requested)
	LobbyManager.verb_selection_opened.connect(_on_verb_selection_opened)
	LobbyManager.verb_selected.connect(_on_verb_selected)
	LobbyManager.draft_started.connect(_on_draft_started)
	LobbyManager.draft_turn_started.connect(_on_draft_turn_started)
	LobbyManager.pair_locked.connect(_on_pair_locked)
	NetworkSession.authoritative_state_received.connect(_on_authoritative_state)
	NetworkSession.session_joined.connect(func(_peer_id: int) -> void:
		_show_status("Connected. Waiting for the host roster."))
	NetworkSession.session_closed.connect(_on_session_closed)


func _show_main_menu() -> void:
	current_screen = SCREEN_MAIN_MENU
	_show_lifecycle_panel()
	_set_panel_height(486.0)
	_clear_content()
	_add_heading("ULTIMATE LEXICAL TRIAL PROGRAMME",
			"Form a Verb Chain. Survive three Experiments. Keep your form.")
	var local_button := _add_button("LOCAL TRIAL", func() -> void:
		game.open_local_lobby())
	local_button.tooltip_text = "Start the configured local roster and choose unique Verbs."
	var network_title := Label.new()
	network_title.text = "HOST OR JOIN"
	network_title.add_theme_font_size_override("font_size", 18)
	network_title.add_theme_color_override("font_color", Color(0.45, 0.82, 0.96))
	content.add_child(network_title)
	var connection_row := HBoxContainer.new()
	connection_row.add_theme_constant_override("separation", 10)
	content.add_child(connection_row)
	address_edit = LineEdit.new()
	address_edit.name = "HostAddress"
	address_edit.placeholder_text = "Host address"
	address_edit.text = "127.0.0.1"
	address_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	connection_row.add_child(address_edit)
	port_spin = SpinBox.new()
	port_spin.name = "SessionPort"
	port_spin.min_value = 1024
	port_spin.max_value = 65535
	port_spin.value = NetworkSession.DEFAULT_PORT
	connection_row.add_child(port_spin)
	_add_button("HOST SESSION", _host_session)
	_add_button("JOIN SESSION", _join_session)
	_add_body("WASD move • Space jumps or Releases during a Drop • "
			+ "Left mouse creates an Impact • Right mouse Expresses your Verb • "
			+ "F8 shows diagnostics • Esc releases the mouse")


func _host_session() -> void:
	var error: Error = game.host_session(int(port_spin.value),
			NetworkSession.DEFAULT_MAX_CLIENTS, game.local_playtest_config.trial_seed)
	if error != OK:
		_show_status("Unable to host session (error %d)." % error)
		return
	_show_verb_selection()


func _join_session() -> void:
	var error: Error = game.join_session(address_edit.text.strip_edges(),
			int(port_spin.value))
	if error != OK:
		_show_status("Unable to join session (error %d)." % error)
		return
	_show_status("Connecting to %s:%d…" % [address_edit.text, int(port_spin.value)])


func _show_verb_selection() -> void:
	current_screen = SCREEN_VERB_SELECTION
	if _selection_deadline_msec < 0 \
			and NetworkSession.is_client():
		_selection_deadline_msec = Time.get_ticks_msec() \
				+ roundi(VERB_SELECTION_SECONDS * 1000.0)
	_show_lifecycle_panel()
	_clear_content()
	var subject_id := _selection_subject_id()
	if subject_id == -1:
		_add_heading("VERB SELECTION", "Waiting for the roster…")
		return
	if LobbyManager.verb_selection_complete():
		_add_heading("VERB SELECTION COMPLETE", _roster_summary())
		if NetworkSession.is_local():
			if TrialCoordinator.current_phase == TrialCoordinator.Phase.IDLE \
					and not game.start_interactive_local_trial():
				_add_body("The Trial cannot start until every Subject has a unique Verb.")
			elif TrialCoordinator.current_phase != TrialCoordinator.Phase.IDLE:
				_add_body("The Semantic Engine is preparing the Pair Draft.")
		elif NetworkSession.is_host():
			_add_button("START TRIAL", func() -> void: game.start_hosted_trial())
		else:
			_add_body("Waiting for the host to start the Trial.")
		return
	_add_heading("VERB SELECTION",
			"Subject %d — claim one unique Verb" % subject_id)
	_add_researcher_remark(RESEARCHER_LINES.verb_selection)
	_add_body("Every Subject keeps this Verb for the complete three-Round Trial.")
	selection_timer_label = _add_body("")
	_refresh_selection_timer()
	var grid := GridContainer.new()
	grid.name = "VerbChoices"
	grid.columns = 3
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	content.add_child(grid)
	var claimed: Array = VerbChainManager.active_players.values()
	for verb: Enums.VerbType in Enums.VerbType.values():
		if verb == Enums.VerbType.NONE or verb in claimed:
			continue
		var cell := VBoxContainer.new()
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(cell)
		var choice := Button.new()
		choice.text = Enums.verb_name(verb).to_upper()
		choice.custom_minimum_size.y = 36.0
		_style_verb_button(choice, AnimationAdapter.VERB_COLOURS.get(verb, Color.WHITE))
		choice.pressed.connect(func() -> void: choose_verb(verb))
		cell.add_child(choice)
		var description := Label.new()
		description.text = VERB_DESCRIPTIONS[verb]
		description.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		description.add_theme_font_size_override("font_size", 14)
		description.add_theme_color_override("font_color", Color(0.73, 0.84, 0.89))
		cell.add_child(description)


## A Verb's own colour marks its button with a left accent and a faint tint.
func _style_verb_button(button: Button, colour: Color) -> void:
	var states: Dictionary = {
		"normal": 0.16, "hover": 0.30, "pressed": 0.42, "focus": 0.30,
	}
	for state: String in states:
		var style := StyleBoxFlat.new()
		style.bg_color = Color(0.05, 0.075, 0.11, 0.96).lerp(colour, states[state])
		style.border_color = colour
		style.border_width_left = 5
		if state == "focus":
			style.draw_center = false
			style.set_border_width_all(1)
			style.border_width_left = 5
		style.set_corner_radius_all(6)
		style.content_margin_left = 14.0
		style.content_margin_right = 10.0
		button.add_theme_stylebox_override(state, style)
	button.add_theme_color_override("font_color", Color(0.94, 0.97, 1.0))
	button.add_theme_color_override("font_hover_color", Color.WHITE)


func choose_verb(verb: Enums.VerbType) -> bool:
	var subject_id := _selection_subject_id()
	if subject_id == -1:
		return false
	if NetworkSession.is_local():
		return game.select_local_lobby_verb(subject_id, verb)
	NetworkSession.request_verb(verb)
	return true


func _on_verb_selection_opened() -> void:
	_selection_deadline_msec = Time.get_ticks_msec() \
			+ roundi(VERB_SELECTION_SECONDS * 1000.0)
	_show_verb_selection()


func _refresh_selection_timer() -> void:
	if selection_timer_label == null or not is_instance_valid(selection_timer_label):
		return
	if _selection_deadline_msec < 0:
		selection_timer_label.text = "Selection clock synchronising…"
		return
	var remaining := maxf((_selection_deadline_msec - Time.get_ticks_msec()) / 1000.0, 0.0)
	selection_timer_label.text = "SELECTION CLOSES IN %02d SECONDS" % ceili(remaining)
	if is_zero_approx(remaining) and NetworkSession.can_simulate():
		_selection_deadline_msec = -1
		game.complete_timed_verb_selection()


func _show_pair_draft() -> void:
	current_screen = SCREEN_PAIR_DRAFT
	_show_lifecycle_panel()
	_clear_content()
	var chooser_id: int = LobbyManager.current_chooser_id
	_add_heading("PAIR DRAFT — ROUND %d" % (RoundManager.current_round_index + 1),
			_draft_order_explanation())
	_add_researcher_remark(RESEARCHER_LINES.pair_draft_remark(
			RoundManager.current_round_index + 1))
	if chooser_id == -1:
		_add_body("The Semantic Engine is assigning the Dispensing Line.")
		return
	var local_can_choose := NetworkSession.is_local() \
			or chooser_id == multiplayer.get_unique_id()
	_add_body("Subject %d chooses a Partner.%s" % [chooser_id,
			"" if local_can_choose else " Waiting for their choice."])
	if not local_can_choose:
		return
	var choices_scroll := ScrollContainer.new()
	choices_scroll.name = "PartnerChoicesScroll"
	choices_scroll.custom_minimum_size.y = 230.0
	choices_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	choices_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	content.add_child(choices_scroll)
	var choices := VBoxContainer.new()
	choices.name = "PartnerChoices"
	choices.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	choices.add_theme_constant_override("separation", 8)
	choices_scroll.add_child(choices)
	for target_id: int in LobbyManager.lobby_players:
		if target_id == chooser_id or VerbChainManager.get_partner_id(target_id) != -1:
			continue
		var verb: Enums.VerbType = VerbChainManager.active_players.get(
				target_id, Enums.VerbType.NONE)
		var choice := Button.new()
		choice.text = "SUBJECT %d — %s" % [target_id,
				Enums.verb_name(verb).to_upper()]
		choice.custom_minimum_size.y = 48.0
		choice.pressed.connect(func() -> void: choose_partner(target_id))
		choices.add_child(choice)


func choose_partner(target_id: int) -> bool:
	var chooser_id: int = LobbyManager.current_chooser_id
	if chooser_id == -1:
		return false
	if NetworkSession.is_local():
		return LobbyManager.request_pairing(chooser_id, target_id)
	NetworkSession.request_pairing(target_id)
	return true


func _show_experiment_brief(protocol: ExperimentProtocol) -> void:
	current_screen = SCREEN_EXPERIMENT_BRIEF
	_show_lifecycle_panel()
	_clear_content()
	if protocol == null:
		_add_heading("EXPERIMENT BRIEF", "Awaiting Protocol details…")
		return
	_add_heading("EXPERIMENT BRIEF — ROUND %d" % RoundManager.current_round_index,
			protocol.display_name.to_upper())
	_add_body("VERB CHAINS\n%s" % _verb_chain_summary())
	_add_body("OBJECTIVE\n%s" % protocol.objective)
	_add_body("CONDITIONS\n%s" % protocol.completion_condition)
	if not protocol.hazards.is_empty():
		_add_body("HAZARDS\n• %s" % "\n• ".join(protocol.hazards))
	var guidance := _local_verb_guidance(protocol)
	if not guidance.is_empty():
		_add_body(guidance)
	_add_researcher_remark(RESEARCHER_LINES.brief_remark(protocol))
	if NetworkSession.can_simulate():
		_add_button("ENTER LABORATORY", func() -> void:
			TrialCoordinator.complete_experiment_brief())
	else:
		_add_body("Waiting for the host to continue.")


func _show_result(round_index: int, ranking: Array) -> void:
	current_screen = SCREEN_RESULT
	_show_lifecycle_panel()
	_clear_content()
	_add_heading("RESULT ANNOUNCEMENT — ROUND %d" % round_index,
			"Individual Round Scores and Trial Ranking")
	for entry: Dictionary in ranking:
		var player_id: int = entry.player_id
		_add_body("%d. SUBJECT %d   ROUND SCORE %d   TRIAL SCORE %d" % [
				entry.rank, player_id,
				ScoreManager.get_round_score(round_index, player_id),
				entry.trial_score])
	if NetworkSession.can_simulate():
		_add_button("CONTINUE", func() -> void:
			TrialCoordinator.complete_result_announcement())
	else:
		_add_body("Waiting for the host to continue.")


## The Researcher's off-the-record beat after a Result Announcement. Each
## Protocol authors its own lines; the Adaptive Containment beat is where the
## Researcher accidentally confirms what the Creatures really are.
func _show_thematic_moment(protocol: ExperimentProtocol) -> void:
	current_screen = SCREEN_THEMATIC_MOMENT
	_show_lifecycle_panel()
	_clear_content()
	_add_heading("FROM THE RESEARCHER'S BOOTH",
			"Assignment Deck • after Round %d" % RoundManager.current_round_index)
	for line: String in RESEARCHER_LINES.thematic_lines(protocol):
		_add_researcher_remark(line)
	if NetworkSession.can_simulate():
		_add_button("CONTINUE", func() -> void:
			TrialCoordinator.complete_thematic_moment())
	else:
		_add_body("Waiting for the host to continue.")


func _show_complete(winner_id: int) -> void:
	current_screen = SCREEN_COMPLETE
	_show_lifecycle_panel()
	_clear_content()
	_add_heading("TRIAL COMPLETE", "SUBJECT %d IS THE TRIAL WINNER" % winner_id)
	_add_body(_ranking_text(ScoreManager.get_trial_ranking()))
	_add_researcher_remark(RESEARCHER_LINES.winner_remark(winner_id,
			CollapseManager.stage != CollapseManager.Stage.INACTIVE))
	_add_button("MAIN MENU", func() -> void:
		game.return_to_main_menu()
		_show_main_menu())


func _on_phase_changed(phase: TrialCoordinator.Phase, _round_index: int,
		protocol: ExperimentProtocol) -> void:
	match phase:
		TrialCoordinator.Phase.VERB_SELECTION:
			_show_verb_selection()
		TrialCoordinator.Phase.PAIR_DRAFT:
			_show_pair_draft()
		TrialCoordinator.Phase.EXPERIMENT_BRIEF:
			_show_experiment_brief(protocol)
		TrialCoordinator.Phase.LABORATORY_ENTRY:
			_hide_lifecycle_panel()
			_on_banner_requested("LABORATORY ENTRY\nSPACE TO RELEASE • WASD TO STEER THE DROP")
		TrialCoordinator.Phase.EXPERIMENT:
			current_screen = SCREEN_HUD
			_hide_lifecycle_panel()
			banner_panel.hide()
			_banner_timer = 0.0
			_refresh_hud()
			hud_panel.show()
		TrialCoordinator.Phase.RECALL:
			_hide_lifecycle_panel()
			_on_banner_requested("RECALL\nRETURNING SUBJECTS TO THE ASSIGNMENT DECK")
		TrialCoordinator.Phase.RESULT_ANNOUNCEMENT:
			_show_result(RoundManager.current_round_index,
					ScoreManager.get_trial_ranking())
		TrialCoordinator.Phase.THEMATIC_MOMENT:
			_show_thematic_moment(protocol)
		TrialCoordinator.Phase.COLLAPSE:
			current_screen = SCREEN_HUD
			_hide_lifecycle_panel()
			hud_panel.show()
			_on_banner_requested("SURVIVE\nALL SURVIVING SUBJECTS ARE IN OVERDRIVE")
			show_researcher_caption(RESEARCHER_LINES.collapse)
		TrialCoordinator.Phase.COMPLETE:
			_show_complete(TrialCoordinator.get_winner_id())


func _on_round_result_announced(round_index: int, _ordered_ids: Array,
		ranking: Array) -> void:
	_show_result(round_index, ranking)


func _on_trial_completed(winner_id: int) -> void:
	_show_complete(winner_id)


func _on_banner_requested(text: String) -> void:
	banner_label.text = text
	_place_banner()
	banner_panel.show()
	_banner_timer = 4.0


func _on_verb_selected(_player_id: int, _verb: Enums.VerbType,
		_seconds_taken: float) -> void:
	if current_screen == SCREEN_VERB_SELECTION:
		call_deferred("_refresh_verb_selection_if_active")


func _on_draft_started(_round_index: int, _draft_order: Array) -> void:
	call_deferred("_refresh_pair_draft_if_active")


func _on_draft_turn_started(_chooser_id: int) -> void:
	call_deferred("_refresh_pair_draft_if_active")


func _on_pair_locked(_chooser_id: int, _target_id: int, _chain: Dictionary) -> void:
	call_deferred("_refresh_pair_draft_if_active")


func _refresh_verb_selection_if_active() -> void:
	if TrialCoordinator.current_phase == TrialCoordinator.Phase.IDLE \
			or TrialCoordinator.current_phase == TrialCoordinator.Phase.VERB_SELECTION:
		_show_verb_selection()


func _refresh_pair_draft_if_active() -> void:
	if TrialCoordinator.current_phase == TrialCoordinator.Phase.PAIR_DRAFT:
		_show_pair_draft()


func _on_authoritative_state(_snapshot: Dictionary) -> void:
	if TrialCoordinator.current_phase == TrialCoordinator.Phase.IDLE \
			and NetworkSession.is_client():
		_show_verb_selection()
	elif TrialCoordinator.current_phase == TrialCoordinator.Phase.PAIR_DRAFT:
		_show_pair_draft()


func _on_session_closed() -> void:
	if current_screen != SCREEN_MAIN_MENU and TrialCoordinator.current_phase \
			== TrialCoordinator.Phase.IDLE:
		_show_main_menu()


func _refresh_hud() -> void:
	var subject: Node = game.local_player
	var in_collapse: bool = TrialCoordinator.current_phase == TrialCoordinator.Phase.COLLAPSE
	if in_collapse:
		phase_label.text = "THE COLLAPSE • %s" % _collapse_stage_text()
		objective_label.text = ("OBJECTIVE: SURVIVE. The last stable Subject "
				+ "becomes the Trial Winner.   •   %d SUBJECTS REMAIN"
				% CollapseManager.surviving_players.size())
	else:
		var protocol: ExperimentProtocol = RoundManager.current_protocol
		phase_label.text = "ROUND %d • %s" % [RoundManager.current_round_index,
				TrialCoordinator.phase_name().to_upper()]
		var remaining_seconds := ceili(TrialCoordinator.experiment_seconds_remaining)
		objective_label.text = "OBJECTIVE: %s   •   TIME REMAINING %02d:%02d" % [
				protocol.objective if protocol != null else "Hold your form.",
				floori(remaining_seconds / 60.0), remaining_seconds % 60]
	if subject == null:
		stability_label.text = "STABILITY —"
		cooldown_label.text = "VERB EXPRESSION —"
		score_label.text = "ROUND SCORE —"
		identity_label.text = ""
		stability_bar.value = 0.0
		cooldown_bar.value = 0.0
		critical_label.hide()
		return
	var player_id: int = subject.get_multiplayer_authority()
	identity_label.text = _identity_text(player_id, in_collapse)
	stability_label.text = "STABILITY %d / %d" % [roundi(subject.stability),
			roundi(subject.BASELINE_STABILITY)]
	_refresh_stability_bar(subject.stability, subject.BASELINE_STABILITY,
			subject.CRITICAL_STABILITY_MAX)
	var remaining: float = subject.get_verb_cooldown_remaining()
	cooldown_label.text = "VERB EXPRESSION %s" % (
			"READY" if remaining <= 0.0 else "%.1fs" % remaining)
	_refresh_cooldown_bar(remaining, subject.get_verb_cooldown() \
			if subject.has_method("get_verb_cooldown") else remaining)
	score_label.text = "ROUND SCORE %d" % ScoreManager.get_round_score(
			RoundManager.current_round_index, player_id)
	if subject.is_destabilised:
		critical_label.text = "◆ ELIMINATED — OBSERVING THE COLLAPSE ◆" \
				if in_collapse else "◆ DESTABILISED — AWAITING RECALL ◆"
		critical_label.modulate.a = 1.0
		critical_label.show()
		return
	critical_label.text = "◆ CRITICAL STABILITY ◆"
	critical_label.visible = subject.stability >= 1.0 \
			and subject.stability <= subject.CRITICAL_STABILITY_MAX
	if critical_label.visible:
		critical_label.modulate.a = 0.7 + 0.3 * sin(Time.get_ticks_msec() / 120.0)


func _refresh_stability_bar(stability: float, baseline: float, critical_max: float) -> void:
	stability_bar.max_value = maxf(baseline, 1.0)
	stability_bar.value = stability
	var colour := COLOUR_STABLE
	if stability <= critical_max:
		colour = COLOUR_CRITICAL
	elif stability <= baseline * 0.5:
		colour = COLOUR_WARNING
	_set_bar_colour(stability_bar, colour)


## Fills toward Verb Expression readiness.
func _refresh_cooldown_bar(remaining: float, cooldown: float) -> void:
	cooldown_bar.max_value = maxf(maxf(cooldown, remaining), 0.01)
	cooldown_bar.value = cooldown_bar.max_value - clampf(remaining, 0.0, cooldown_bar.max_value)
	_set_bar_colour(cooldown_bar, COLOUR_READY if remaining <= 0.0 else COLOUR_WARNING)


func _set_bar_colour(bar: ProgressBar, colour: Color) -> void:
	var fill := bar.get_theme_stylebox("fill") as StyleBoxFlat
	if fill != null and fill.bg_color != colour:
		fill.bg_color = colour


func _place_banner() -> void:
	banner_panel.offset_top = BANNER_TOP_WITH_HUD if hud_panel.visible \
			else BANNER_TOP_WITHOUT_HUD


func _identity_text(player_id: int, in_collapse: bool) -> String:
	var verb_text: String = Enums.verb_name(VerbChainManager.active_players.get(
			player_id, Enums.VerbType.NONE)).to_upper()
	if in_collapse:
		return "SUBJECT %d • %s • OVERDRIVE" % [player_id, verb_text]
	var partner_id: int = VerbChainManager.get_partner_id(player_id)
	if partner_id == player_id:
		return "SUBJECT %d • %s • SELF-CHAIN • OVERDRIVE" % [player_id, verb_text]
	if partner_id == -1:
		return "SUBJECT %d • %s • NO ACTIVE CHAIN" % [player_id, verb_text]
	return "SUBJECT %d • %s • PARTNER SUBJECT %d — %s" % [player_id, verb_text,
			partner_id, Enums.verb_name(VerbChainManager.active_players.get(
					partner_id, Enums.VerbType.NONE)).to_upper()]


func _collapse_stage_text() -> String:
	match CollapseManager.stage:
		CollapseManager.Stage.PROTECTED_ORIENTATION:
			return "ORIENTATION WINDOW"
		CollapseManager.Stage.PERIMETER_ROUTES_OPEN:
			return "SERVICE ROUTES OPEN"
		CollapseManager.Stage.CORE_SHORTCUTS_OPEN:
			return "CORE SHORTCUTS OPEN"
		CollapseManager.Stage.FAILURE_TELEGRAPH:
			return "LABORATORY FAILURE IMMINENT"
		CollapseManager.Stage.FAILURE_ACTIVE:
			return "LABORATORY FAILURE ACTIVE"
	return "SURVIVE"


func presentation_snapshot() -> Dictionary:
	return {
		"screen": current_screen,
		"lifecycle_text": _control_text(content),
		"banner_text": banner_label.text,
		"hud_text": _control_text(hud_panel),
		"critical_cue_visible": critical_label.is_visible_in_tree(),
		"critical_cue_text": critical_label.text,
		"researcher_caption_text": researcher_caption_label.text \
				if researcher_caption.visible else "",
		"diagnostics_strip_text": diagnostics_strip.text,
		"diagnostics_visible": diagnostics_panel.visible,
		"diagnostics_text": diagnostics_text.text,
	}


func toggle_diagnostics() -> void:
	var show_view: bool = not diagnostics_panel.visible
	diagnostics_backdrop.visible = show_view
	diagnostics_panel.visible = show_view
	if show_view:
		_refresh_diagnostics_view()
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif not panel.visible:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _copy_diagnostics() -> void:
	DisplayServer.clipboard_set(SessionDiagnostics.summary_json())
	diagnostics_status.text = "Summary copied. It is also stored at %s" \
			% SessionDiagnostics.summary_file_path()


func _refresh_diagnostics_strip() -> void:
	if diagnostics_strip == null:
		return
	diagnostics_strip.text = "BUILD %s  •  SEED %d  •  F8 DIAGNOSTICS" % [
			SessionDiagnostics.build_identifier(), _display_seed()]


func _refresh_diagnostics_view() -> void:
	var summary := SessionDiagnostics.summary_json()
	if diagnostics_text.text != summary:
		diagnostics_text.text = summary
	if diagnostics_status.text.is_empty():
		diagnostics_status.text = "Privacy-safe local summary • %s" \
				% SessionDiagnostics.summary_file_path()


func _display_seed() -> int:
	if NetworkSession.trial_seed != 0:
		return NetworkSession.trial_seed
	if game != null and game.active_seed != 0:
		return game.active_seed
	if SessionDiagnostics.current_seed() != 0:
		return SessionDiagnostics.current_seed()
	return game.local_playtest_config.trial_seed if game != null else 0


func _selection_subject_id() -> int:
	if NetworkSession.is_local():
		for player_id: int in LobbyManager.lobby_players:
			if VerbChainManager.active_players.get(player_id, Enums.VerbType.NONE) \
					== Enums.VerbType.NONE:
				return player_id
		return LobbyManager.lobby_players[0] if not LobbyManager.lobby_players.is_empty() else -1
	var own_id: int = multiplayer.get_unique_id()
	return own_id if own_id in LobbyManager.lobby_players else -1


func _draft_order_explanation() -> String:
	if RoundManager.current_round_index == 0:
		return "Slowest Verb claim chooses first. Each Subject belongs to one Verb Chain."
	return "Lowest Trial Score chooses first. Every Round creates new Pairs."


func _roster_summary() -> String:
	var lines: Array[String] = []
	for player_id: int in LobbyManager.lobby_players:
		lines.append("Subject %d — %s" % [player_id, Enums.verb_name(
				VerbChainManager.active_players.get(player_id, Enums.VerbType.NONE)).to_upper()])
	return "\n".join(lines)


func _ranking_text(ranking: Array) -> String:
	var lines: Array[String] = []
	for entry: Dictionary in ranking:
		lines.append("%d. Subject %d — %d Trial Score" % [
				entry.rank, entry.player_id, entry.trial_score])
	return "\n".join(lines)


func _verb_chain_summary() -> String:
	var lines: Array[String] = []
	var chain_ids: Array = VerbChainManager.verb_chains.keys()
	chain_ids.sort()
	for chain_id: int in chain_ids:
		var chain: Dictionary = VerbChainManager.verb_chains[chain_id]
		if chain.is_self_chain:
			lines.append("Subject %d forms a Self-Chain — Overdrive active" \
					% chain.player_a_id)
		else:
			lines.append("Subject %d + Subject %d" % [
					chain.player_a_id, chain.player_b_id])
	return "\n".join(lines) if not lines.is_empty() else "Assignment pending"


func _show_status(message: String) -> void:
	_show_lifecycle_panel()
	_clear_content()
	_add_heading("SESSION", message)
	_add_button("MAIN MENU", _show_main_menu)


func _show_lifecycle_panel() -> void:
	_set_panel_height(600.0)
	backdrop.show()
	panel.show()
	hud_panel.hide()
	banner_panel.hide()
	researcher_caption.hide()
	_banner_timer = 0.0
	_caption_timer = 0.0
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _set_panel_height(height: float) -> void:
	panel.custom_minimum_size = Vector2(720.0, height)
	panel.offset_top = -height * 0.5
	panel.offset_bottom = height * 0.5


func _hide_lifecycle_panel() -> void:
	backdrop.hide()
	panel.hide()
	hud_panel.hide()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if diagnostics_panel.visible \
			else Input.MOUSE_MODE_CAPTURED


func _clear_content() -> void:
	for child: Node in content.get_children():
		content.remove_child(child)
		child.queue_free()
	content_scroll.scroll_vertical = 0


func _add_heading(title: String, subtitle: String) -> void:
	var title_label := Label.new()
	title_label.text = title
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_label.add_theme_font_size_override("font_size", 28)
	title_label.add_theme_color_override("font_color", Color(0.76, 0.94, 1.0))
	content.add_child(title_label)
	var subtitle_label := Label.new()
	subtitle_label.text = subtitle
	subtitle_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	subtitle_label.add_theme_font_size_override("font_size", 17)
	subtitle_label.add_theme_color_override("font_color", Color(0.74, 0.79, 0.84))
	content.add_child(subtitle_label)


func _add_body(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", 16)
	label.add_theme_color_override("font_color", Color(0.88, 0.91, 0.94))
	content.add_child(label)
	return label


func _add_button(text: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size.y = 46.0
	button.add_theme_font_size_override("font_size", 17)
	button.pressed.connect(callback)
	content.add_child(button)
	return button


## A Researcher line inside the lifecycle panel. The Engine speaks in the
## panel's formal headings; the Researcher speaks in these warm asides.
func _add_researcher_remark(text: String) -> void:
	if text.is_empty():
		return
	var remark := PanelContainer.new()
	remark.name = "ResearcherRemark"
	remark.add_theme_stylebox_override("panel", _researcher_style())
	remark.add_child(_researcher_label(text))
	content.add_child(remark)


## Shows a Researcher line over live play without opening the lifecycle panel.
func show_researcher_caption(text: String) -> void:
	if text.is_empty():
		return
	researcher_caption_label.text = _researcher_text(text)
	researcher_caption.show()
	_caption_timer = RESEARCHER_CAPTION_SECONDS


func _researcher_label(text: String) -> Label:
	var label := Label.new()
	label.text = _researcher_text(text)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", 16)
	label.add_theme_color_override("font_color", Color(0.98, 0.93, 0.80))
	return label


func _researcher_text(text: String) -> String:
	return "RESEARCHER  ›  %s" % text if not text.is_empty() else ""


func _researcher_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.13, 0.11, 0.06, 0.94)
	style.border_color = COLOUR_RESEARCHER
	style.border_width_left = 5
	style.set_corner_radius_all(6)
	style.content_margin_left = 16.0
	style.content_margin_right = 14.0
	style.content_margin_top = 10.0
	style.content_margin_bottom = 10.0
	return style


## The local Subject's authored answer to this Protocol, if the Protocol
## authors one for its Verb. Network clients see their own Subject's answer.
func _local_verb_guidance(protocol: ExperimentProtocol) -> String:
	var subject: Node = game.local_player if game != null else null
	if subject == null or protocol.verb_answers.is_empty():
		return ""
	var verb: Enums.VerbType = VerbChainManager.active_players.get(
			subject.get_multiplayer_authority(), Enums.VerbType.NONE)
	var answer: String = str(protocol.verb_answers.get(
			Enums.verb_name(verb).capitalize(), ""))
	if answer.is_empty():
		return ""
	return "YOUR VERB — %s\n%s" % [Enums.verb_name(verb).to_upper(), answer]


func _hud_label(text: String, font_size: int, expand: bool = true) -> Label:
	var label := Label.new()
	label.text = text
	if expand:
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Color(0.88, 0.95, 0.98))
	return label


func _hud_bar(bar_name: String, width: float) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.name = bar_name
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(width, 8.0)
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var background := StyleBoxFlat.new()
	background.bg_color = Color(0.12, 0.19, 0.25, 0.95)
	background.border_color = Color(0.28, 0.44, 0.54, 0.9)
	background.set_border_width_all(1)
	background.set_corner_radius_all(4)
	var fill := StyleBoxFlat.new()
	fill.bg_color = COLOUR_STABLE
	fill.set_corner_radius_all(4)
	bar.add_theme_stylebox_override("background", background)
	bar.add_theme_stylebox_override("fill", fill)
	return bar


func _panel_style(background: Color, border: Color, width: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.border_color = border
	style.set_border_width_all(1)
	style.border_width_top = width
	style.shadow_color = Color(0.0, 0.012, 0.025, 0.48)
	style.shadow_size = 4
	style.set_corner_radius_all(10)
	style.content_margin_left = 22.0
	style.content_margin_right = 22.0
	style.content_margin_top = 18.0
	style.content_margin_bottom = 18.0
	return style


func _control_text(root: Node) -> String:
	var parts: Array[String] = []
	if root is Label or root is Button:
		parts.append(root.text)
	for child: Node in root.get_children():
		var child_text := _control_text(child)
		if not child_text.is_empty():
			parts.append(child_text)
	return "\n".join(parts)
