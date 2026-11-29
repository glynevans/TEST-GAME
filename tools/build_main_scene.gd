extends SceneTree
## Builds res://scenes/main.tscn (a root node carrying the level script) and
## points the project's main scene at it. Re-run after renaming the script:
##   godot --headless --path . --script res://tools/build_main_scene.gd

func _init() -> void:
	var root := Node3D.new()
	root.name = "Main"
	root.set_script(load("res://scripts/world/camden_block.gd"))
	var packed := PackedScene.new()
	if packed.pack(root) != OK:
		printerr("pack failed")
		quit(1)
		return
	if ResourceSaver.save(packed, "res://scenes/main.tscn") != OK:
		printerr("save failed")
		quit(1)
		return
	root.free()
	ProjectSettings.set_setting("application/run/main_scene", "res://scenes/main.tscn")
	ProjectSettings.set_setting("physics/common/physics_interpolation", true)
	ProjectSettings.set_setting("display/window/size/viewport_width", 1600)
	ProjectSettings.set_setting("display/window/size/viewport_height", 900)
	if ProjectSettings.save() != OK:
		printerr("project settings save failed")
		quit(1)
		return
	print("built res://scenes/main.tscn")
	quit(0)
