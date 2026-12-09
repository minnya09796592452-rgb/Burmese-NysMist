extends Control

const IMPORT_DIR := "user://imports"
const EXPORT_DIR := "user://exports"

var file_dialog: FileDialog
var viewport_container: SubViewportContainer
var sub_viewport: SubViewport
var camera: Camera3D
var model_root: Node3D
var loaded_model: Node3D
var selected_object: Node3D
var status_label: Label
var object_picker: OptionButton
var inspector_panel: PanelContainer
var inspector_title: Label
var transform_fields: Array[SpinBox] = []
var active_tool := "SELECT"
var current_file := ""
var touch_points: Dictionary = {}
var dragging := false
var last_pointer := Vector2.ZERO
var pinch_distance := 0.0
var camera_distance := 4.0
var camera_yaw := 0.0
var camera_pitch := -0.15
var export_dialog_open := false

func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(IMPORT_DIR))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(EXPORT_DIR))
	_build_scene_viewport()
	_build_interface()
	_update_camera()
	_set_status("Import a model or add a primitive to begin.")

func _build_scene_viewport() -> void:
	viewport_container = SubViewportContainer.new()
	viewport_container.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	viewport_container.stretch = true
	viewport_container.gui_input.connect(_on_viewport_input)
	add_child(viewport_container)

	sub_viewport = SubViewport.new()
	sub_viewport.size = Vector2i(1280, 720)
	sub_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport_container.add_child(sub_viewport)

	var world := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color("#17283d")
	sky_material.sky_horizon_color = Color("#71869a")
	sky_material.ground_bottom_color = Color("#101923")
	sky_material.ground_horizon_color = Color("#3a4b5b")
	sky.sky_material = sky_material
	environment.sky = sky
	world.environment = environment
	sub_viewport.add_child(world)

	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-42, -28, 0)
	light.light_energy = 1.6
	sub_viewport.add_child(light)

	model_root = Node3D.new()
	model_root.name = "SceneObjects"
	sub_viewport.add_child(model_root)

	camera = Camera3D.new()
	camera.current = true
	sub_viewport.add_child(camera)

func _build_interface() -> void:
	var top := PanelContainer.new()
	top.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	top.offset_bottom = 58
	top.add_theme_stylebox_override("panel", _panel_style(Color("#f0141d2b")))
	add_child(top)
	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 8)
	top.add_child(top_row)
	var brand := Label.new()
	brand.text = "◈  3D EDITOR"
	brand.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	brand.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	brand.add_theme_font_size_override("font_size", 17)
	brand.add_theme_color_override("font_color", Color("#f3f6fb"))
	top_row.add_child(brand)
	_add_button(top_row, "IMPORT", _open_model_dialog, Vector2(86, 44))
	_add_button(top_row, "SAVE GLB", _export_model, Vector2(96, 44))
	_add_button(top_row, "⋯", _show_actions, Vector2(48, 44))

	inspector_panel = PanelContainer.new()
	inspector_panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	inspector_panel.offset_left = 10
	inspector_panel.offset_right = -10
	inspector_panel.offset_top = -270
	inspector_panel.offset_bottom = -88
	inspector_panel.add_theme_stylebox_override("panel", _panel_style(Color("#f0182231")))
	add_child(inspector_panel)
	var inspector := VBoxContainer.new()
	inspector.add_theme_constant_override("separation", 7)
	inspector_panel.add_child(inspector)

	var inspector_header := HBoxContainer.new()
	inspector.add_child(inspector_header)
	inspector_title = Label.new()
	inspector_title.text = "OBJECT"
	inspector_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inspector_title.add_theme_color_override("font_color", Color("#f1f5fb"))
	inspector_title.add_theme_font_size_override("font_size", 14)
	inspector_header.add_child(inspector_title)
	_add_button(inspector_header, "HIDE", _toggle_inspector, Vector2(62, 34))

	var object_row := HBoxContainer.new()
	object_row.add_theme_constant_override("separation", 8)
	inspector.add_child(object_row)
	var object_label := Label.new()
	object_label.text = "Object"
	object_label.custom_minimum_size.x = 62
	object_row.add_child(object_label)
	object_picker = OptionButton.new()
	object_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	object_picker.custom_minimum_size.y = 40
	object_picker.item_selected.connect(_on_object_picked)
	object_row.add_child(object_picker)

	var axis_row := HBoxContainer.new()
	axis_row.add_theme_constant_override("separation", 6)
	inspector.add_child(axis_row)
	for axis in ["X", "Y", "Z"]:
		var axis_column := VBoxContainer.new()
		axis_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		axis_row.add_child(axis_column)
		var axis_label := Label.new()
		axis_label.text = axis + "  " + active_tool
		axis_label.add_theme_font_size_override("font_size", 11)
		axis_column.add_child(axis_label)
		var field := SpinBox.new()
		field.min_value = -999.0
		field.max_value = 999.0
		field.step = 0.1
		field.custom_minimum_size.y = 40
		field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		field.value_changed.connect(_on_transform_value_changed.bind(axis_row.get_child_count() - 1))
		axis_column.add_child(field)
		transform_fields.append(field)

	var texture_row := HBoxContainer.new()
	texture_row.add_theme_constant_override("separation", 8)
	inspector.add_child(texture_row)
	_add_button(texture_row, "APPLY TEXTURE", _open_texture_dialog, Vector2(0, 40))
	_add_button(texture_row, "FRAME OBJECT", _frame_selected, Vector2(0, 40))

	var dock := PanelContainer.new()
	dock.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	dock.offset_top = -82
	dock.add_theme_stylebox_override("panel", _panel_style(Color("#f0141d2b")))
	add_child(dock)
	var dock_scroll := HScrollContainer.new()
	dock_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dock.add_child(dock_scroll)
	var tools := HBoxContainer.new()
	tools.add_theme_constant_override("separation", 8)
	dock_scroll.add_child(tools)
	_add_button(tools, "+ ADD", _add_primitive, Vector2(82, 58))
	_add_button(tools, "SELECT", func(): _set_tool("SELECT"), Vector2(82, 58))
	_add_button(tools, "MOVE", func(): _set_tool("MOVE"), Vector2(76, 58))
	_add_button(tools, "ROTATE", func(): _set_tool("ROTATE"), Vector2(82, 58))
	_add_button(tools, "SCALE", func(): _set_tool("SCALE"), Vector2(76, 58))
	_add_button(tools, "MATERIAL", _toggle_inspector, Vector2(100, 58))
	_add_button(tools, "OBJECTS", _refresh_object_list, Vector2(90, 58))

	var status_panel := PanelContainer.new()
	status_panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	status_panel.offset_top = -112
	status_panel.offset_bottom = -84
	status_panel.add_theme_stylebox_override("panel", _panel_style(Color("#d90b111b")))
	add_child(status_panel)
	status_label = Label.new()
	status_label.text = "One finger: orbit  •  Two fingers: zoom"
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	status_label.add_theme_font_size_override("font_size", 11)
	status_label.add_theme_color_override("font_color", Color("#c1cede"))
	status_panel.add_child(status_label)

	file_dialog = FileDialog.new()
	file_dialog.access = FileDialog.ACCESS_FILESYSTEM
	file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	file_dialog.use_native_dialog = true
	file_dialog.file_selected.connect(_on_file_selected)
	add_child(file_dialog)

func _panel_style(color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.corner_radius_top_left = 12
	style.corner_radius_top_right = 12
	style.corner_radius_bottom_left = 12
	style.corner_radius_bottom_right = 12
	style.content_margin_left = 10
	style.content_margin_right = 10
	style.content_margin_top = 7
	style.content_margin_bottom = 7
	return style

func _add_button(parent: Node, caption: String, callback: Callable, button_size: Vector2) -> void:
	var button := Button.new()
	button.text = caption
	button.custom_minimum_size = button_size
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL if button_size.x == 0 else Control.SIZE_SHRINK_CENTER
	button.add_theme_font_size_override("font_size", 12)
	button.pressed.connect(callback)
	parent.add_child(button)

func _open_model_dialog() -> void:
	export_dialog_open = false
	file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	file_dialog.filters = PackedStringArray(["*.glb, *.gltf ; 3D models"])
	file_dialog.title = "Import 3D Model"
	file_dialog.popup_centered_ratio(0.9)

func _open_texture_dialog() -> void:
	export_dialog_open = false
	if selected_object == null:
		_set_status("Select an object before applying a texture.")
		return
	file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	file_dialog.filters = PackedStringArray(["*.png, *.jpg, *.jpeg, *.webp ; Images"])
	file_dialog.title = "Choose Texture Image"
	file_dialog.popup_centered_ratio(0.9)

func _on_file_selected(path: String) -> void:
	if export_dialog_open:
		export_dialog_open = false
		_export_to_path(path)
		return
	var extension := path.get_extension().to_lower()
	if extension in ["glb", "gltf"]:
		_load_model(path)
	elif extension in ["png", "jpg", "jpeg", "webp"]:
		_apply_texture(path)
	else:
		_set_status("Unsupported file type: " + extension)

func _load_model(path: String) -> void:
	_set_status("Importing " + path.get_file() + " …")
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	var error := document.append_from_file(path, state)
	if error != OK:
		_set_status("Import failed. Error code: " + str(error))
		return
	var instance := document.generate_scene(state)
	if instance == null or not instance is Node3D:
		_set_status("Could not create a 3D scene from this file.")
		return
	selected_object = null
	for child in model_root.get_children():
		model_root.remove_child(child)
		child.queue_free()
	loaded_model = instance as Node3D
	model_root.add_child(loaded_model)
	selected_object = loaded_model
	current_file = path
	_refresh_object_list()
	_frame_selected()
	_set_status("Imported: " + path.get_file())

func _add_primitive() -> void:
	var menu := PopupMenu.new()
	menu.add_item("Cube", 0)
	menu.add_item("Sphere", 1)
	menu.add_item("Cylinder", 2)
	menu.id_pressed.connect(_on_primitive_chosen)
	add_child(menu)
	menu.position = Vector2i(16, int(size.y - 170))
	menu.popup()

func _on_primitive_chosen(id: int) -> void:
	var mesh_instance := MeshInstance3D.new()
	match id:
		0:
			mesh_instance.mesh = BoxMesh.new()
			mesh_instance.name = "Cube"
		1:
			mesh_instance.mesh = SphereMesh.new()
			mesh_instance.name = "Sphere"
		2:
			mesh_instance.mesh = CylinderMesh.new()
			mesh_instance.name = "Cylinder"
	model_root.add_child(mesh_instance)
	selected_object = mesh_instance
	_refresh_object_list()
	_sync_transform_fields()
	_set_status("Added " + mesh_instance.name)

func _refresh_object_list() -> void:
	if object_picker == null:
		return
	object_picker.clear()
	var objects := _get_scene_objects()
	for index in range(objects.size()):
		object_picker.add_item(objects[index].name, index)
		if objects[index] == selected_object:
			object_picker.select(index)
	if objects.is_empty():
		inspector_title.text = "NO OBJECT SELECTED"
	else:
		_sync_transform_fields()

func _get_scene_objects() -> Array[Node3D]:
	var objects: Array[Node3D] = []
	for child in model_root.get_children():
		if child is Node3D:
			objects.append(child)
	return objects

func _on_object_picked(index: int) -> void:
	var objects := _get_scene_objects()
	if index >= 0 and index < objects.size():
		selected_object = objects[index]
		_sync_transform_fields()
		_set_status("Selected: " + selected_object.name)

func _set_tool(tool_name: String) -> void:
	active_tool = tool_name
	for index in range(3):
		var axis_column := inspector_panel.get_child(0).get_child(2).get_child(index)
		axis_column.get_child(0).text = ["X", "Y", "Z"][index] + "  " + active_tool
	_sync_transform_fields()
	_set_status(tool_name.capitalize() + " tool selected. Edit the X / Y / Z values below.")

func _on_transform_value_changed(value: float, axis: int) -> void:
	if selected_object == null:
		return
	var vector := selected_object.position
	match active_tool:
		"MOVE":
			vector[axis] = value
			selected_object.position = vector
		"ROTATE":
			var rotation := selected_object.rotation_degrees
			rotation[axis] = value
			selected_object.rotation_degrees = rotation
		"SCALE":
			var scale_value := selected_object.scale
			scale_value[axis] = maxf(0.01, value)
			selected_object.scale = scale_value
		_:
			return

func _sync_transform_fields() -> void:
	if selected_object == null:
		inspector_title.text = "OBJECT"
		return
	inspector_title.text = selected_object.name + "  •  " + active_tool
	var values := selected_object.position
	match active_tool:
		"ROTATE":
			values = selected_object.rotation_degrees
		"SCALE":
			values = selected_object.scale
	for axis in range(3):
		transform_fields[axis].set_value_no_signal(values[axis])

func _toggle_inspector() -> void:
	inspector_panel.visible = not inspector_panel.visible

func _frame_selected() -> void:
	if selected_object == null:
		selected_object = _first_object()
	if selected_object == null:
		return
	var bounds := _calculate_bounds(selected_object)
	var center := bounds.position + bounds.size * 0.5
	var radius := maxf(bounds.size.length() * 0.5, 0.5)
	camera_distance = clampf(radius * 2.8, 1.5, 30.0)
	camera_yaw = 0.0
	camera_pitch = -0.15
	camera.look_at(center, Vector3.UP)
	_update_camera(center)
	_sync_transform_fields()

func _first_object() -> Node3D:
	var objects := _get_scene_objects()
	return objects[0] if not objects.is_empty() else null

func _calculate_bounds(node: Node3D) -> AABB:
	var bounds := AABB()
	var found := false
	var meshes := node.find_children("*", "MeshInstance3D", true, false)
	if node is MeshInstance3D:
		meshes.push_front(node)
	for item in meshes:
		var mesh_node := item as MeshInstance3D
		var local_bounds := mesh_node.get_aabb()
		var transformed := mesh_node.global_transform * local_bounds
		if not found:
			bounds = transformed
			found = true
		else:
			bounds = bounds.merge(transformed)
	if not found:
		bounds = AABB(node.global_position - Vector3.ONE * 0.5, Vector3.ONE)
	return bounds

func _apply_texture(path: String) -> void:
	var image := Image.load_from_file(path)
	if image == null or image.is_empty():
		_set_status("Could not load image: " + path.get_file())
		return
	var texture := ImageTexture.create_from_image(image)
	var meshes := selected_object.find_children("*", "MeshInstance3D", true, false)
	if selected_object is MeshInstance3D:
		meshes.push_front(selected_object)
	var applied := 0
	for item in meshes:
		var mesh_node := item as MeshInstance3D
		var material := mesh_node.get_active_material(0)
		var standard := StandardMaterial3D.new()
		if material is StandardMaterial3D:
			standard = (material as StandardMaterial3D).duplicate() as StandardMaterial3D
		standard.albedo_texture = texture
		mesh_node.material_override = standard
		applied += 1
	if applied == 0:
		_set_status("No mesh found under the selected object.")
	else:
		_set_status("Texture applied to %d mesh(es): %s" % [applied, path.get_file()])

func _export_model() -> void:
	if model_root.get_child_count() == 0:
		_set_status("Add or import a model before exporting.")
		return
	file_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	file_dialog.filters = PackedStringArray(["*.glb ; GL Transmission Format"])
	file_dialog.current_file = "NYAMIST_Asset.glb"
	file_dialog.title = "Export GLB"
	file_dialog.popup_centered_ratio(0.9)
	export_dialog_open = true

func _export_to_path(path: String) -> void:
	var output_path := path
	if output_path.get_extension().to_lower() != "glb":
		output_path += ".glb"
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	var error := document.append_from_scene(model_root, state)
	if error == OK:
		error = document.write_to_filesystem(state, output_path)
	if error != OK:
		_set_status("GLB export failed. Error code: " + str(error))
	else:
		_set_status("Saved GLB: " + output_path)

func _show_actions() -> void:
	var menu := PopupMenu.new()
	menu.add_item("Reset View", 0)
	menu.add_item("Show / Hide Inspector", 1)
	menu.add_item("Export GLB", 2)
	menu.id_pressed.connect(func(id: int) -> void:
		match id:
			0:
				camera_distance = 4.0
				camera_yaw = 0.0
				camera_pitch = -0.15
				_update_camera()
			1:
				_toggle_inspector()
			2:
				_export_model()
	)
	add_child(menu)
	menu.position = Vector2i(int(size.x - 190), 62)
	menu.popup()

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
				camera_distance = clampf(camera_distance * pinch_distance / new_distance, 0.35, 100.0)
				_update_camera()
			pinch_distance = new_distance
		elif dragging:
			_orbit_camera(event.position)
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			dragging = event.pressed
			last_pointer = event.position
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP:
			camera_distance = maxf(0.35, camera_distance * 0.88)
			_update_camera()
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			camera_distance = minf(100.0, camera_distance * 1.12)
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

func _update_camera(target: Vector3 = Vector3.ZERO) -> void:
	if camera == null:
		return
	var direction := Vector3(
		sin(camera_yaw) * cos(camera_pitch),
		sin(camera_pitch),
		cos(camera_yaw) * cos(camera_pitch)
	)
	camera.position = target + direction * camera_distance
	camera.look_at(target, Vector3.UP)

func _set_status(message: String) -> void:
	if status_label != null:
		status_label.text = message
