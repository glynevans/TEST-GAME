extends SceneTree
## Generates res://art/atlas.png: the pixel-art detail atlas (8x8 tiles of
## 64x64 px). Deterministic, so re-running gives the same image.
##   godot --headless --path . --script res://tools/make_atlas.gd
##
## Tiles 0-31 repeat across surfaces (1 tile = 4 m, 16 px per metre).
## Tiles 32-63 are stretched to fit one face of a box (windows, doors, posters).
## Greyscale tiles are tinted by the box colour; colour tiles are drawn as-is.
## Keep the tile numbers in sync with StyleKit.Tile.

const T := 64
var img: Image
var rng := RandomNumberGenerator.new()


func _init() -> void:
	rng.seed = 1975
	img = Image.create(T * 8, T * 8, false, Image.FORMAT_RGBA8)
	img.fill(Color.WHITE)
	# Repeating materials
	_tile(1, _brick)
	_tile(2, _render)
	_tile(3, _boards)
	_tile(4, _corrugated)
	_tile(5, _shutter)
	_tile(6, _slate)
	_tile(7, _paving)
	_tile(8, _asphalt)
	_tile(9, _concrete)
	_tile(10, _checker)
	_tile(11, _carpet)
	_tile(12, _floorboards)
	_tile(13, _wall_tiles)
	# Fitted pieces
	_tile(32, _sash_window)
	_tile(33, _shopfront)
	_tile(34, _front_door)
	_tile(35, _sign_frame)
	for i in 4:
		_tile(36 + i, _poster.bind(i))
	for i in 3:
		_tile(40 + i, _graffiti.bind(i))
	DirAccess.make_dir_recursive_absolute("res://art")
	var err := img.save_png("res://art/atlas.png")
	print("atlas saved: ", err == OK)
	quit(0 if err == OK else 1)


func _tile(index: int, painter: Callable) -> void:
	var ox := (index % 8) * T
	var oy := (index / 8) * T
	for y in T:
		for x in T:
			img.set_pixel(ox + x, oy + y, painter.call(x, y))


func _g(v: float) -> Color:
	return Color(v, v, v, 1.0)


func _noise(x: int, y: int, amount: float) -> float:
	var h := hash(Vector2i(x, y)) % 1000 / 1000.0
	return (h - 0.5) * amount


# --- repeating ---------------------------------------------------------------

func _brick(x: int, y: int) -> Color:
	# Chunky 8x4 px bricks (0.5 m x 0.25 m), half-bond.
	var row := y / 4
	var bx := (x + (4 if row % 2 == 1 else 0)) % 8
	if y % 4 == 3 or bx == 7:
		return _g(0.72)
	var shade := 0.93 + _noise(x / 8 + row * 13, row, 0.14)
	return _g(shade + _noise(x, y, 0.04))


func _render(x: int, y: int) -> Color:
	# Painted stucco with rusticated joints every metre.
	if y % 16 == 15 or (y / 16 % 2 == 0 and x % 32 == 31):
		return _g(0.8)
	return _g(0.97 + _noise(x, y, 0.05))


func _boards(x: int, y: int) -> Color:
	if x % 8 == 7:
		return _g(0.7)
	return _g(0.9 + _noise(x / 8, y / 3, 0.12))


func _corrugated(x: int, _y: int) -> Color:
	return _g(0.78 + 0.18 * absf(sin(x * PI / 4.0)))


func _shutter(x: int, y: int) -> Color:
	if y % 4 == 0:
		return _g(0.68)
	if y % 4 == 1:
		return _g(1.0)
	return _g(0.88 + _noise(x / 16, y, 0.03))


func _slate(x: int, y: int) -> Color:
	var row := y / 6
	var sx := (x + (5 if row % 2 == 1 else 0)) % 10
	if y % 6 == 5 or sx == 9:
		return _g(0.65)
	return _g(0.85 + _noise(sx / 10 + row * 7, row, 0.12))


func _paving(x: int, y: int) -> Color:
	# 1 m slabs with grout lines and a few cracked ones.
	if x % 16 == 0 or y % 16 == 0:
		return _g(0.8)
	return _g(0.96 + _noise(x / 16 * 5 + y / 16, 0, 0.06) + _noise(x, y, 0.04))


func _asphalt(x: int, y: int) -> Color:
	return _g(0.9 + _noise(x, y, 0.16))


func _concrete(x: int, y: int) -> Color:
	var crack := absf(x - 20 - int(6.0 * sin(y * 0.15))) < 1 and y > 10 and y < 50
	return _g(0.82 if crack else 0.94 + _noise(x / 2, y / 2, 0.08))


func _checker(x: int, y: int) -> Color:
	return _g(1.0 if (x / 8 + y / 8) % 2 == 0 else 0.35)


func _carpet(x: int, y: int) -> Color:
	return _g(0.9 + _noise(x, y, 0.12))


func _floorboards(x: int, y: int) -> Color:
	var row := y / 6
	if y % 6 == 5 or (x + row * 23) % 40 == 0:
		return _g(0.66)
	return _g(0.9 + _noise(row, (x + row * 23) / 40, 0.14))


func _wall_tiles(x: int, y: int) -> Color:
	return _g(0.78 if x % 8 == 0 or y % 8 == 0 else 1.0)


# --- fitted ------------------------------------------------------------------

func _sash_window(x: int, y: int) -> Color:
	# Frame, sash bar across the middle, two vertical glazing bars.
	var frame := x < 5 or x > 58 or y < 5 or y > 58
	var bars := (y >= 30 and y <= 33) or x == 21 or x == 22 or x == 42 or x == 43
	if frame:
		return _g(1.0)
	if bars:
		return _g(0.95)
	# Glass: tinted by the window colour, a little reflection streak.
	return _g(0.82 if (x + y) % 23 < 3 else 0.7)


func _shopfront(x: int, y: int) -> Color:
	var frame := x < 3 or x > 60 or y < 3 or y > 60 or x == 31 or x == 32
	var stall_riser := y > 52
	if frame:
		return _g(1.0)
	if stall_riser:
		return _g(0.55)
	return _g(0.9 if (x + y) % 29 < 4 else 0.78)


func _front_door(x: int, y: int) -> Color:
	if x < 4 or x > 59 or y < 3:
		return _g(1.0)  # frame
	if y < 14:
		return _g(0.7 if (x / 8) % 2 == 0 else 0.62)  # fanlight
	if (x == 46 or x == 47) and (y == 36 or y == 37):
		return Color(1.0, 0.85, 0.3)  # brass knob (colour)
	if y >= 30 and y <= 32 and x > 22 and x < 42:
		return _g(0.4)  # letterbox
	var panel := (x > 10 and x < 29 or x > 35 and x < 54) and (y > 18 and y < 28 or y > 38 and y < 58)
	return _g(0.82 if panel else 0.95)


func _sign_frame(x: int, y: int) -> Color:
	if x < 3 or x > 60 or y < 3 or y > 60:
		return _g(0.6)
	return _g(1.0)


func _poster(x: int, y: int, variant: int) -> Color:
	var palettes := [
		[Color("ff5d8f"), Color("1a1024"), Color("ffd23f")],
		[Color("3bceac"), Color("f4efe6"), Color("7b5cff")],
		[Color("ffd23f"), Color("ee4266"), Color("1a1024")],
		[Color("1a1024"), Color("4cc9f0"), Color("ff8c42")],
	]
	var p: Array = palettes[variant]
	if x < 2 or x > 61 or y < 2 or y > 61:
		return Color("f4efe6")
	# Big shape, then "headline" bars of fake text.
	var cx := 32 + (variant - 1.5) * 6
	if Vector2(x, y).distance_to(Vector2(cx, 24)) < 14 - variant:
		return p[2]
	if y > 44 and y < 49 and x > 8 and x < 56:
		return p[1]
	if y > 52 and y < 55 and x > 8 and x < 40 + variant * 4:
		return p[1]
	return p[0]


func _graffiti(x: int, y: int, variant: int) -> Color:
	# Transparent-looking tags are hard without alpha blending, so these are
	# painted panels: a bright background with a chunky letter-ish scrawl.
	var bg: Color = [Color("4cc9f0"), Color("ffd23f"), Color("b5179e")][variant]
	var ink: Color = [Color("1a1024"), Color("ee4266"), Color("f4efe6")][variant]
	var fill: Color = [Color("ff5d8f"), Color("3bceac"), Color("ffd23f")][variant]
	var t := x / 64.0 * TAU * (1.5 + variant * 0.5)
	var curve := 32 + int(14.0 * sin(t + variant)) + int(6.0 * sin(t * 2.7))
	var d := absi(y - curve)
	if d < 4:
		return fill
	if d < 6:
		return ink
	if _noise(x, y, 1.0) > 0.47:
		return ink  # spray speckle
	return bg
