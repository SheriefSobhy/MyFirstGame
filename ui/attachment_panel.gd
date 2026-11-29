extends Control
## The in-match attachment panel for the gun in hand (hud.gd opens it, from a
## tap on the weapon panel or the pause menu; the game is paused meanwhile).
## Left: the gun's slots with what's on each. Right: the owned attachments that
## fit the selected slot, and None. A choice applies at once (player.gd
## set_attachment) and is saved as the gun's setup, like in the Armory.
## Close with the Close button or a tap outside the box.

signal closed

const Weapons := preload("res://weapon_stats.gd")
const AttCfg := preload("res://attachments_config.gd")
const WeaponPanel := preload("res://ui/weapon_panel.gd")
const THEME := preload("res://ui/theme.tres")
const COLOR_GOLD := Color(1.0, 0.8, 0.35)

var player: Node
var index := 0                 # weapon_stats.gd LIST: the gun being set up
var slot := ""                 # the slot whose choices are shown
var box: PanelContainer
var close_button: Button
var slot_buttons := {}         # slot -> Button
var choice_buttons := {}       # attachment id ("" = None) -> Button

var _title: Label
var _choices: GridContainer
var _hint: Label
var _pressed_outside := false


func _init() -> void:
	name = "AttachmentPanel"
	visible = false


func _ready() -> void:
	theme = THEME
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.45)
	dim.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	dim.mouse_filter = MOUSE_FILTER_STOP
	dim.gui_input.connect(_on_outside_input)
	add_child(dim)

	box = PanelContainer.new()
	box.set_anchors_and_offsets_preset(PRESET_CENTER)
	box.offset_left = -500
	box.offset_right = 500
	box.offset_top = -300
	box.offset_bottom = 300
	add_child(box)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	box.add_child(column)

	var header := HBoxContainer.new()
	column.add_child(header)
	_title = _label("", 32, COLOR_GOLD)
	_title.size_flags_horizontal = SIZE_EXPAND_FILL
	header.add_child(_title)
	close_button = _button("Close", Vector2(200, 72), 28)
	close_button.name = "Close"
	close_button.pressed.connect(close)
	header.add_child(close_button)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 20)
	row.size_flags_vertical = SIZE_EXPAND_FILL
	column.add_child(row)
	var slots := VBoxContainer.new()
	slots.custom_minimum_size = Vector2(340, 0)
	slots.add_theme_constant_override("separation", 8)
	row.add_child(slots)
	for s: String in AttCfg.SLOTS:
		var b := _button("", Vector2(0, 84), 24)
		b.name = "Slot_" + s
		b.toggle_mode = true
		b.pressed.connect(select_slot.bind(s))
		slots.add_child(b)
		slot_buttons[s] = b
	var right := VBoxContainer.new()
	right.size_flags_horizontal = SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 10)
	row.add_child(right)
	_choices = GridContainer.new()
	_choices.columns = 2
	_choices.add_theme_constant_override("h_separation", 10)
	_choices.add_theme_constant_override("v_separation", 10)
	right.add_child(_choices)
	_hint = _label("", 20, Color(1, 1, 1, 0.65))
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	right.add_child(_hint)


## Shows the panel for weapon `weapon_index` (its first slot selected).
func open(weapon_index: int) -> void:
	index = weapon_index
	_pressed_outside = false
	var slots: Array = AttCfg.slots_of(Weapons.LIST[index].view_model)
	_title.text = "Attachments: %s" % Weapons.LIST[index].name
	for s: String in slot_buttons:
		slot_buttons[s].visible = s in slots
	visible = true
	select_slot(slot if slot in slots else slots[0])
	if not DisplayServer.is_touchscreen_available():
		close_button.grab_focus()


func close() -> void:
	if not visible:
		return
	visible = false
	closed.emit()


## The owned attachments that fit `s` on this gun, plus "" (None) first.
func options(s: String) -> Array:
	var out: Array = [""]
	for id: String in AttCfg.for_slot(Weapons.LIST[index].view_model, s):
		if Progress.owns_attachment(id):
			out.append(id)
	return out


func select_slot(s: String) -> void:
	slot = s
	for c in _choices.get_children():
		_choices.remove_child(c)
		c.queue_free()
	choice_buttons.clear()
	var ids := options(s)
	for id: String in ids:
		var b := _button("None" if id == "" else AttCfg.LIST[id].name, Vector2(290, 84), 22)
		b.name = "Choice_" + (id if id != "" else "none")
		b.toggle_mode = true
		b.size_flags_horizontal = SIZE_EXPAND_FILL
		if id != "":
			b.icon = WeaponPanel.attachment_icon(id)
			b.add_theme_constant_override("icon_max_width", 56)
		b.pressed.connect(choose.bind(id))
		_choices.add_child(b)
		choice_buttons[id] = b
	_hint.text = "" if ids.size() > 1 else "You don't own a %s attachment for this gun yet. Get one in the Armory." \
			% AttCfg.SLOT_NAMES[s].to_lower()
	_refresh()


## Puts `id` ("" = none) in the selected slot, now and as the saved setup.
func choose(id: String) -> void:
	var weapon_name: String = Weapons.LIST[index].name
	player.set_attachment(index, slot, id)
	if id == "":
		Progress.unequip_attachment(weapon_name, slot)
	else:
		Progress.equip_attachment(weapon_name, id)
	_refresh()


func _refresh() -> void:
	for s: String in slot_buttons:
		var on: String = player.attachment(index, s)
		var b: Button = slot_buttons[s]
		b.text = "%s\n%s" % [AttCfg.SLOT_NAMES[s], AttCfg.LIST[on].short if on != "" else "None"]
		b.set_pressed_no_signal(s == slot)
	for id: String in choice_buttons:
		choice_buttons[id].set_pressed_no_signal(player.attachment(index, slot) == id)


# A tap outside the box closes. It takes both the press and the release here,
# so the end of the tap that opened the panel doesn't close it again, and the
# game is only running again once the finger is already up.
func _on_outside_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_pressed_outside = true
		elif _pressed_outside:
			_pressed_outside = false
			close()


func _label(text: String, font_size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	return l


func _button(text: String, min_size: Vector2, font_size: int) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = min_size
	b.focus_mode = FOCUS_NONE if DisplayServer.is_touchscreen_available() else FOCUS_ALL
	b.add_theme_font_size_override("font_size", font_size)
	return b
