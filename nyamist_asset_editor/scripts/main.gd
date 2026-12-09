extends Control

const APP_TITLE := "NYAMIST ASSET EDITOR"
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
var current_file := ""
var dragging := false
var last_pointer := Vector2.ZERO
var camera_distance := 4.0
var camera_yaw := 0.0
var camera_pitch := -0.15

func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(IMPORT_DIR))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(EXPORT_DIR))
	_build_interface()
	_update_camera()
	_set_status("Ready — open a GLB or glTF model.")

func _build_interface() -> void:
	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 0)
	add_child(root)

	var header := HBoxContainer.new()
	header.custom_minimum_size.y = 58
	header.add_theme_constant_override("separation", 10)
	header.add_theme_stylebox_override("panel", _panel_style(Color("#111827")))
	root.add_child(header)

	var brand := Label.new()
	brand.text = "  ◈  " + APP_TITLE
	brand.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	brand.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	brand.add_theme_font_size_override("font_size", 19)
	brand.add_theme_color_override("font_color", Color("#e8f1ff"))
	header.add_child(brand)

	_add_button(header, "OPEN 3D", _open_model_dialog)
	_add_button(header, "OPEN TEXTURE", _open_texture_dialog)
	_add_button(header, "EXPORT GLB", _export_model)
	_add_button(header, "RESET VIEW", _reset_view)

	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 0)
	root.add_child(body)

	var sidebar := VBoxContainer.new()
	sidebar.custom_minimum_size.x = 245
	sidebar.add_theme_stylebox_override("panel", _panel_style(Color("#151d2b")))
	body.add_child(sidebar)

	var file_title := Label.new()
	file_title.text = "  PROJECT FILES"
	file_title.custom_minimum_size.y = 42
	file_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	file_title.add_theme_font_size_override("font_size", 14)
	sidebar.add_child(file_title)

	var file_hint := Label.new()
	file_hint.text = "  Import GLB / glTF to preview"
	file_hint.add_theme_font_size_override("font_size", 11)
	file_hint.add_theme_color_override("font_color", Color("#91a0b8"))
	sidebar.add_child(file_hint)

	details_label = Label.new()
	details_label.text = "  No model loaded.\n\n  Supported preview:\n  • .glb\n  • .gltf\n\n  Textures can be\n  opened separately."
	details_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	details_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	details_label.add_theme_color_override("font_color", Color("#c2cde0"))
	sidebar.add_child(details_label)

	var center := VBoxContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(center)

	viewport_container = SubViewportContainer.new()
	viewport_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	viewport_container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	viewport_container.stretch = true
	viewport_container.gui_input.connect(_on_viewport_input)
	center.add_child(viewport_container)

	sub_viewport = SubViewport.new()
	sub_viewport.size = Vector2i(1280, 720)
	sub_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	sub_viewport.transparent_bg = false
	viewport_container.add_child(sub_viewport)

	var world := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color("#18243a")
	sky_material.sky_horizon_color = Color("#66758b")
	sky_material.ground_bottom_color = Color("#101722")
	sky_material.ground_horizon_color = Color("#455268")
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

	var footer := HBoxContainer.new()
	footer.custom_minimum_size.y = 36
	footer.add_theme_stylebox_override("panel", _panel_style(Color("#111827")))
	root.add_child(footer)
	status_label = Label.new()
	status_label.text = "Ready"
	status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	status_label.add_theme_color_override("font_color", Color("#9eb1cc"))
	footer.add_child(status_label)

	file_dialog = FileDialog.new()
	file_dialog.access = FileDialog.ACCESS_FILESYSTEM
	file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	file_dialog.use_native_dialog = true
	add_child(file_dialog)

func _panel_style(color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.content_margin_left = 8
	style.content_margin_right = 8
	style.content_margin_top = 6
	style.content_margin_bottom = 6
	return style

func _add_button(parent: Node, caption: String, callback: Callable) -> void:
	var button := Button.new()
	button.text = caption
	button.custom_minimum_size = Vector2(108, 42)
	button.pressed.connect(callback)
	parent.add_child(button)

func _open_model_dialog() -> void:
	file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	file_dialog.filters = PackedStringArray(["*.glb, *.gltf ; 3D models"])
	if file_dialog.file_selected.is_connected(_on_model_selected):
		file_dialog.file_selected.disconnect(_on_model_selected)
	if file_dialog.file_selected.is_connected(_on_texture_selected):
		file_dialog.file_selected.disconnect(_on_texture_selected)
	file_dialog.file_selected.connect(_on_model_selected)
	file_dialog.popup_centered_ratio(0.88)

func _open_texture_dialog() -> void:
	file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	file_dialog.filters = PackedStringArray(["*.png, *.jpg, *.jpeg, *.webp, *.tga ; Images"])
	if file_dialog.file_selected.is_connected(_on_model_selected):
		file_dialog.file_selected.disconnect(_on_model_selected)
	if file_dialog.file_selected.is_connected(_on_texture_selected):
		file_dialog.file_selected.disconnect(_on_texture_selected)
	file_dialog.file_selected.connect(_on_texture_selected)
	file_dialog.popup_centered_ratio(0.88)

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
	details_label.text = "  MODEL\n  " + path.get_file() + "\n\n  Format: " + extension.to_upper() + "\n  Preview: Loaded\n\n  Drag: Orbit\n  Wheel: Zoom\n\n  Export: GLB"
	_set_status("Loaded: " + path.get_file())

func _on_texture_selected(path: String) -> void:
	var image := Image.load_from_file(path)
	if image == null or image.is_empty():
		_set_status("Could not read image: " + path.get_file())
		return
	var texture := ImageTexture.create_from_image(image)
	var window := Window.new()
	window.title = "Texture Preview — " + path.get_file()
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
		_set_status("Load a GLB/glTF model before exporting.")
		return
	var output_path := EXPORT_DIR.path_join("NYAMIST_Export_" + str(Time.get_unix_time_from_system()) + ".glb")
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	var error := document.append_from_scene(loaded_model, state)
	if error == OK:
		error = document.write_to_filesystem(state, output_path)
	if error != OK:
		_set_status("GLB export failed. Error code: " + str(error))
	else:
		_set_status("Exported to " + output_path)

func _on_viewport_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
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
	elif event is InputEventScreenTouch:
		dragging = event.pressed
		last_pointer = event.position
	elif event is InputEventScreenDrag and dragging:
		_orbit_camera(event.position)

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
		status_label.text = "  " + message
