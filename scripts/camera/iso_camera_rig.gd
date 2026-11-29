class_name IsoCameraRig
extends Node3D
## Rotatable isometric camera. Orthographic, follows a target smoothly and
## can be turned all the way around the world:
##   Q / E            snap-rotate 90 degrees
##   right mouse drag free rotate (horizontal) and tilt (vertical)
##   mouse wheel      zoom
##   R                reset view

@export var target_path: NodePath
@export var follow_rate := 7.0
@export var turn_rate := 9.0
@export var distance := 60.0
@export var zoom := 34.0
@export var min_zoom := 16.0
@export var max_zoom := 70.0
@export var pitch_deg := -42.0
@export var min_pitch_deg := -72.0
@export var max_pitch_deg := -24.0
@export var drag_sensitivity := 0.006
@export var xray_radius := 7.0

var yaw := deg_to_rad(45.0)
var target_yaw := deg_to_rad(45.0)
var pitch := 0.0
var target_pitch := 0.0
var target_zoom := 0.0

var _target: Node3D
var _yaw_node: Node3D
var _pitch_node: Node3D
var camera: Camera3D
var _dragging := false
var _trauma := 0.0
## Extra follow offset (world xz): shooters push the view toward where you
## aim, cars push it ahead of where you're going. Smoothed here.
var look_offset := Vector3.ZERO
var _look := Vector3.ZERO


## Kick the camera (explosions, crashes). 0..1, decays quickly.
func shake(amount: float) -> void:
	_trauma = clampf(_trauma + amount, 0.0, 1.0)


func _ready() -> void:
	top_level = true
	pitch = deg_to_rad(pitch_deg)
	target_pitch = pitch
	target_zoom = zoom
	_yaw_node = Node3D.new()
	_yaw_node.name = "Yaw"
	add_child(_yaw_node)
	_pitch_node = Node3D.new()
	_pitch_node.name = "Pitch"
	_yaw_node.add_child(_pitch_node)
	camera = Camera3D.new()
	camera.name = "Camera3D"
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = zoom
	camera.near = 0.5
	camera.far = 400.0
	camera.position = Vector3(0, 0, distance)
	_pitch_node.add_child(camera)
	camera.make_current()
	_target = get_node_or_null(target_path) as Node3D
	if _target:
		global_position = _target.global_position
	_apply()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("cam_rotate_left"):
		rotate_step(-1)
	elif event.is_action_pressed("cam_rotate_right"):
		rotate_step(1)
	elif event.is_action_pressed("cam_reset"):
		target_yaw = snappedf(target_yaw, PI * 0.5) + PI * 0.25
		target_pitch = deg_to_rad(pitch_deg)
		target_zoom = zoom
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		# Middle-drag orbits; the wheel zooms only with Shift held (plain
		# wheel switches weapons); right button is aiming.
		if mb.button_index == MOUSE_BUTTON_MIDDLE:
			_dragging = mb.pressed
		elif not mb.shift_pressed:
			pass
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom_by(0.9)
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom_by(1.1)
	elif event.is_action_pressed("zoom_in"):
		zoom_by(0.85)
	elif event.is_action_pressed("zoom_out"):
		zoom_by(1.18)
	elif event is InputEventMouseMotion and _dragging:
		orbit((event as InputEventMouseMotion).screen_relative)


## Drag-to-orbit, shared by right-mouse drag and one-finger touch drag.
func orbit(screen_delta: Vector2) -> void:
	target_yaw -= screen_delta.x * drag_sensitivity
	target_pitch = clampf(target_pitch - screen_delta.y * drag_sensitivity,
		deg_to_rad(min_pitch_deg), deg_to_rad(max_pitch_deg))


## factor < 1 zooms in, > 1 zooms out (wheel and pinch).
func zoom_by(factor: float) -> void:
	target_zoom = clampf(target_zoom * factor, min_zoom, max_zoom)


## Turn the view a quarter turn. dir = -1 (left) or 1 (right).
func rotate_step(dir: int) -> void:
	target_yaw += dir * PI * 0.5


## Jump straight to a view, skipping smoothing (used by tests and captures).
func snap_to(new_yaw: float, new_pitch := INF) -> void:
	yaw = new_yaw
	target_yaw = new_yaw
	if new_pitch != INF:
		pitch = new_pitch
		target_pitch = new_pitch
	if _target:
		global_position = _target.global_position
	_apply()


func _process(delta: float) -> void:
	# Frame-rate independent smoothing (see camera-systems skill).
	var t_follow := 1.0 - exp(-follow_rate * delta)
	var t_turn := 1.0 - exp(-turn_rate * delta)
	if _target:
		_look = _look.lerp(look_offset, 1.0 - exp(-4.0 * delta))
		var goal := _target.get_global_transform_interpolated().origin + _look
		global_position = global_position.lerp(goal, t_follow)
	yaw = lerpf(yaw, target_yaw, t_turn)
	pitch = lerpf(pitch, target_pitch, t_turn)
	camera.size = lerpf(camera.size, target_zoom, t_turn)
	_trauma = maxf(0.0, _trauma - delta * 1.6)
	var s := _trauma * _trauma * 0.9
	camera.position = Vector3(randf_range(-s, s), randf_range(-s, s), distance)
	_apply()


func _apply() -> void:
	_yaw_node.rotation.y = yaw
	_pitch_node.rotation.x = pitch
	var focus := global_position
	if _target:
		focus = _target.get_global_transform_interpolated().origin + Vector3.UP * 1.0
	StyleKit.update_focus(focus, view_direction(), xray_radius * camera.size / zoom)


## World-space direction the camera looks along.
func view_direction() -> Vector3:
	return -camera.global_basis.z


## Camera's forward and right flattened onto the ground, for movement input.
func ground_basis() -> Array[Vector3]:
	var fwd := Vector3(-sin(yaw), 0.0, -cos(yaw))
	var right := Vector3(cos(yaw), 0.0, -sin(yaw))
	return [fwd, right]
