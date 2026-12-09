extends Control

const APP_TITLE := "NYAMIST"
const IMPORT_DIR := "user://imports"
const EXPORT_DIR := "user://exports"

var file_dialog: FileDialog
var viewport_container: SubViewportContainer
var sub_viewport: SubViewport
var camera: Camera3D
var model_root: Node3D
var loaded_model: Node3D
var status_label: Label
var details_label: Label
var file_panel: PanelContainer
var current_file := ""
var dragging := false
var last_pointer := Vector2.ZERO
var touch_points: Dictionary = {}
var pinch_distance := 0.0
var camera_distance := 4.0
var camera_yaw := 0.0
var camera_pitch := -0.15

func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(IMPORT_DIR))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(EXPORT_DIR))
	_build_interface()
	_update_camera()
	_set_status("Ready — open a 3D model.")

func _build_interface() -> void:
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(root)

	viewport_container = SubViewportContainer.new()
	viewport_container.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	viewport_container.stretch = true
	viewport_container.gui_input.connect(_on_viewport_input)
	root.add_child(viewport_container)

	sub_viewport = SubViewport.new()
	sub_viewport.size = Vector2i(1080, 1920)
	sub_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	sub_viewport.transparent_bg = false
	viewport_container.add_child(sub_viewport)

	var world := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color("#111b2b")
	sky_material.sky_horizon_color = Color("#34465d")
	sky_material.ground_bottom_color = Color("#0a1019")
	sky_material.ground_horizon_color = Color("#26364a")
	sky.sky_material = sky_material
	environment.sky = sky
	world.environment = environment
	sub_viewport.add_child(world)

	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-42, -28, 0)
	light.light_energy = 1.6
	sub_viewport.add_child(light)

	model_root = Node3D.new()
	model_root.name = "PreviewRoot"
	sub_viewport.add_child(model_root)

	camera = Camera3D.new()
	camera.current = true
	sub_viewport.add_child(camera)
	_update_camera()

	# Compact top bar: the viewport remains the main workspace.
	var top := PanelContainer.new()
	top.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	top.offset_bottom = 64
	top.add_theme_stylebox_override("panel", _panel_style(Color("#e6111824")))
	root.add_child(top)

	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 8)
	top.add_child(top_row)
	var brand := Label.new()
	brand.text = "◈  " + APP_TITLE
	brand.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	brand.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	brand.add_theme_font_size_override("font_size", 18)
	brand.add_theme_color_override("font_color", Color("#f1f5fb"))
	top_row.add_child(brand)
	_add_button(top_row, "FILES", _toggle_file_panel, Vector2(76, 48))
	_add_button(top_row, "⋯", _show_actions, Vector2(52, 48))

	# Floating file drawer, hidden until requested.
	file_panel = PanelContainer.new()
	file_panel.position = Vector2(12, 76)
	file_panel.size = Vector2(280, 250)
	file_panel.visible = false
	file_panel.add_theme_stylebox_override("panel", _panel_style(Color("#f0182231")))
	root.add_child(file_panel)
	var file_column := VBoxContainer.new()
	file_column.add_theme_constant_override("separation", 8)
	file_panel.add_child(file_column)
	var file_heading := Label.new()
	file_heading.text = "PROJECT"
	file_heading.add_theme_font_size_override("font_size", 14)
	file_heading.add_theme_color_override("font_color", Color("#a9bdd5"))
	file_column.add_child(file_heading)
	details_label = Label.new()
	details_label.text = "No model loaded.\n\nOpen a GLB or glTF file to preview."
	details_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	details_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	details_label.add_theme_color_override("font_color", Color("#e1e9f4"))
	file_column.add_child(details_label)
	_add_button(file_column, "OPEN 3D MODEL", _open_model_dialog, Vector2(0, 48))
	_add_button(file_column, "OPEN TEXTURE", _open_texture_dialog, Vector2(0, 48))

	# Bottom touch dock: large targets, reachable with one hand.
	var bottom := PanelContainer.new()
	bottom.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	bottom.offset_top = -76
	bottom.add_theme_stylebox_override("panel", _panel_style(Color("#ed111a28")))
	root.add_child(bottom)
	var dock := HBoxContainer.new()
	dock.alignment = BoxContainer.ALIGNMENT_CENTER
	dock.add_theme_constant_override("separation", 10)
	bottom.add_child(dock)
	_add_button(dock, "OPEN", _open_model_dialog, Vector2(92, 56))
	_add_button(dock, "TEXTURE", _open_texture_dialog, Vector2(100, 56))
	_add_button(dock, "RESET", _reset_view, Vector2(88, 56))
	_add_button(dock, "EXPORT", _export_model, Vector2(96, 56))

	var status_panel := PanelContainer.new()
	status_panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	status_panel.offset_top = -112
	status_panel.offset_bottom = -78
	status_panel.add_theme_stylebox_override("panel", _panel_style(Color("#b90b111b")))
	root.add_child(status_panel)
	status_label = Label.new()
	status_label.text = "Drag to orbit  •  Pinch to zoom"
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	status_label.add_theme_font_size_override("font_size", 12)
	status_label.add_theme_color_override("font_color", Color("#c1cede"))
	status_panel.add_child(status_label)

	file_dialog = FileDialog.new()
	file_dialog.access = FileDialog.ACCESS_FILESYSTEM
	file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	file_dialog.use_native_dialog = true
	add_child(file_dialog)

func _panel_style(color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.corner_radius_top_left = 14
	style.corner_radius_top_right = 14
	style.corner_radius_bottom_left = 14
	style.corner_radius_bottom_right = 14
	style.content_margin_left = 12
	style.content_margin_right = 12
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	return style

func _add_button(parent: Node, caption: String, callback: Callable, button_size: Vector2 = Vector2(108, 48)) -> void:
	var button := Button.new()
	button.text = caption
	button.custom_minimum_size = button_size
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL if button_size.x == 0 else Control.SIZE_SHRINK_CENTER
	button.add_theme_font_size_override("font_size", 13)
	button.pressed.connect(callback)
	parent.add_child(button)

func _toggle_file_panel() -> void:
	file_panel.visible = not file_panel.visible

func _show_actions() -> void:
	var popup := PopupMenu.new()
	popup.add_item("Reset View", 0)
	popup.add_item("Export GLB", 1)
	popup.id_pressed.connect(func(id: int) -> void:
		if id == 0:
			_reset_view()
		elif id == 1:
			_export_model()
	)
	add_child(popup)
	popup.position = Vector2i(int(size.x - 190), 68)
	popup.popup()

func _open_model_dialog() -> void:
	file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	file_dialog.filters = PackedStringArray(["*.glb, *.gltf ; 3D models"])
	if file_dialog.file_selected.is_connected(_on_model_selected):
		file_dialog.file_selected.disconnect(_on_model_selected)
	if file_dialog.file_selected.is_connected(_on_texture_selected):
		file_dialog.file_selected.disconnect(_on_texture_selected)
	file_dialog.file_selected.connect(_on_model_selected)
	file_dialog.popup_centered_ratio(0.92)

func _open_texture_dialog() -> void:
	file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	file_dialog.filters = PackedStringArray(["*.png, *.jpg, *.jpeg, *.webp, *.tga ; Images"])
	if file_dialog.file_selected.is_connected(_on_model_selected):
		file_dialog.file_selected.disconnect(_on_model_selected)
	if file_dialog.file_selected.is_connected(_on_texture_selected):
		file_dialog.file_selected.disconnect(_on_texture_selected)
	file_dialog.file_selected.connect(_on_texture_selected)
	file_dialog.popup_centered_ratio(0.92)

func _on_model_selected(path: String) -> void:
	var extension := path.get_extension().to_lower()
	if extension not in ["glb", "gltf"]:
		_set_status("Unsupported model format: " + extension)
		return
	_set_status("Loading " + path.get_file() + " …")
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	var error := document.append_from_file(path, state)
	if error != OK:
		_set_status("Could not load model. Error code: " + str(error))
		return
	var instance := document.generate_scene(state)
	if instance == null:
		_set_status("GLTF scene generation failed.")
		return
	if loaded_model != null:
		loaded_model.queue_free()
	loaded_model = instance as Node3D
	if loaded_model == null:
		_set_status("The file did not contain a 3D scene.")
		return
	model_root.add_child(loaded_model)
	current_file = path
	camera_distance = 4.0
	camera_yaw = 0.0
	camera_pitch = -0.15
	_update_camera()
	details_label.text = "MODEL\n" + path.get_file() + "\n\nFormat: " + extension.to_upper() + "\nStatus: Loaded"
	file_panel.visible = false
	_set_status("Drag to orbit  •  Pinch to zoom")

func _on_texture_selected(path: String) -> void:
	var image := Image.load_from_file(path)
	if image == null or image.is_empty():
		_set_status("Could not read image: " + path.get_file())
		return
	var texture := ImageTexture.create_from_image(image)
	var window := Window.new()
	window.title = "Texture — " + path.get_file()
	window.size = Vector2i(720, 560)
	var preview := TextureRect.new()
	preview.texture = texture
	preview.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
	preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	preview.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	window.add_child(preview)
	add_child(window)
	window.popup_centered()
	_set_status("Texture: %s  (%d × %d)" % [path.get_file(), image.get_width(), image.get_height()])

func _export_model() -> void:
	if loaded_model == null:
		_set_status("Open a model before exporting.")
		return
	var output_path := EXPORT_DIR.path_join("NYAMIST_Export_" + str(Time.get_unix_time_from_system()) + ".glb")
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	var error := document.append_from_scene(loaded_model, state)
	if error == OK:
		error = document.write_to_filesystem(state, ProjectSettings.globalize_path(output_path))
	if error != OK:
		_set_status("GLB export failed. Error code: " + str(error))
	else:
		_set_status("Exported: " + output_path)

func _on_viewport_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed:
			touch_points[event.index] = event.position
			if touch_points.size() == 1:
				dragging = true
				last_pointer = event.position
			elif touch_points.size() == 2:
				dragging = false
				pinch_distance = _current_pinch_distance()
		else:
			touch_points.erase(event.index)
			dragging = touch_points.size() == 1
			if dragging:
				for point in touch_points.values():
					last_pointer = point
					break
			pinch_distance = _current_pinch_distance() if touch_points.size() == 2 else 0.0
	elif event is InputEventScreenDrag:
		if touch_points.has(event.index):
			touch_points[event.index] = event.position
		if touch_points.size() >= 2:
			var new_distance := _current_pinch_distance()
			if pinch_distance > 0.0 and new_distance > 0.0:
				camera_distance = clampf(camera_distance * pinch_distance / new_distance, 0.4, 30.0)
				_update_camera()
			pinch_distance = new_distance
		elif dragging:
			_orbit_camera(event.position)
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			dragging = event.pressed
			last_pointer = event.position
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP:
			camera_distance = maxf(0.4, camera_distance * 0.88)
			_update_camera()
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			camera_distance = minf(30.0, camera_distance * 1.12)
			_update_camera()
	elif event is InputEventMouseMotion and dragging:
		_orbit_camera(event.position)

func _current_pinch_distance() -> float:
	if touch_points.size() < 2:
		return 0.0
	var points: Array = touch_points.values()
	return (points[0] as Vector2).distance_to(points[1] as Vector2)

func _orbit_camera(position: Vector2) -> void:
	var delta := position - last_pointer
	last_pointer = position
	camera_yaw -= delta.x * 0.008
	camera_pitch = clampf(camera_pitch - delta.y * 0.008, -1.45, 1.45)
	_update_camera()

func _update_camera() -> void:
	if camera == null:
		return
	var direction := Vector3(
		sin(camera_yaw) * cos(camera_pitch),
		sin(camera_pitch),
		cos(camera_yaw) * cos(camera_pitch)
	)
	camera.position = direction * camera_distance
	camera.look_at(Vector3.ZERO, Vector3.UP)

func _reset_view() -> void:
	camera_distance = 4.0
	camera_yaw = 0.0
	camera_pitch = -0.15
	_update_camera()
	_set_status("View reset.")

func _set_status(message: String) -> void:
	if status_label != null:
		status_label.text = message
