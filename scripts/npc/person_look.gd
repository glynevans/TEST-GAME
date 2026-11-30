class_name PersonLook
extends RefCounted
## Voxel people at a finer grain (voxels of about 4-8 cm, a "32-bit era"
## look rather than one box per limb): shoes with soles, trousers with
## cuffs, a jacket or top with collar and cuffs, hands, a face (eyes,
## brows, nose, mouth), and one of several hairstyles or hats, sometimes a
## scarf or beard. Faces -Z, feet at y = 0, about 1.95 m tall.

const SKINS: Array[Color] = [Color("f1c9a5"), Color("e0a77f"), Color("c68642"), Color("8d5524"), Color("5c3a21")]
const HAIRS: Array[Color] = [Color("1a1024"), Color("3b2417"), Color("6d4c41"), Color("c99a5b"), Color("ff5d8f"), Color("4cc9f0"), Color("d9d9d9")]
const TOPS: Array[Color] = [Color("2b2d42"), Color("6b2737"), Color("1f5e3a"), Color("c9b79c"), Color("3d5a80"),
	Color("ee4266"), Color("ffd23f"), Color("7b5cff"), Color("e9e4da"), Color("101418")]
const BOTTOMS: Array[Color] = [Color("2b3a67"), Color("1d1d24"), Color("4a4a52"), Color("6b5a45"), Color("3a4a3a")]
const SHOES: Array[Color] = [Color("111111"), Color("f2f2f2"), Color("6b3b22"), Color("b33939")]

## Picks colours and features from `rng`; returns them so callers can add
## matching parts (e.g. a separate arm).
static func roll(rng: RandomNumberGenerator) -> Dictionary:
	return {
		"skin": SKINS[rng.randi() % SKINS.size()],
		"hair": HAIRS[rng.randi() % HAIRS.size()],
		"top": TOPS[rng.randi() % TOPS.size()],
		"bottom": BOTTOMS[rng.randi() % BOTTOMS.size()],
		"shoe": SHOES[rng.randi() % SHOES.size()],
		"hair_style": rng.randi() % 6,       # short, long, bun, beanie, cap, shaved
		"scarf": rng.randf() < 0.25,
		"beard": rng.randf() < 0.2,
		"jacket": rng.randf() < 0.55,
		"scarf_col": TOPS[rng.randi() % TOPS.size()],
	}


static func _b(b: StyleKit.Builder, pos: Vector3, size: Vector3, col: Color, glow := 0.0) -> void:
	b.box(Transform3D(Basis(), pos), size, col, glow)


## Everything but (optionally) the right arm.
static func body(b: StyleKit.Builder, look: Dictionary, right_arm := true) -> void:
	var skin: Color = look.skin
	var top: Color = look.top
	var bottom: Color = look.bottom
	var shoe: Color = look.shoe
	for s in [-1.0, 1.0]:
		var x: float = s * 0.13
		# Shoe: upper, toe cap, sole.
		_b(b, Vector3(x, 0.09, -0.02), Vector3(0.2, 0.14, 0.3), shoe)
		_b(b, Vector3(x, 0.05, -0.17), Vector3(0.2, 0.08, 0.08), shoe.darkened(0.15))
		_b(b, Vector3(x, 0.02, -0.03), Vector3(0.22, 0.04, 0.34), shoe.lightened(0.5))
		# Leg with a turned-up cuff and a knee seam.
		_b(b, Vector3(x, 0.52, 0), Vector3(0.2, 0.72, 0.24), bottom)
		_b(b, Vector3(x, 0.2, 0), Vector3(0.22, 0.06, 0.26), bottom.darkened(0.25))
		_b(b, Vector3(x, 0.5, -0.121), Vector3(0.12, 0.03, 0.02), bottom.darkened(0.2))
	_b(b, Vector3(0, 0.9, 0), Vector3(0.5, 0.07, 0.27), Color("2a1f1a"))          # belt
	_b(b, Vector3(0, 0.9, -0.14), Vector3(0.08, 0.06, 0.02), Color("c9b37a"))      # buckle
	# Torso: top, collar, and an open jacket over a shirt.
	_b(b, Vector3(0, 1.2, 0), Vector3(0.56, 0.6, 0.3), top)
	if look.jacket:
		_b(b, Vector3(0, 1.17, -0.155), Vector3(0.14, 0.5, 0.02), top.lightened(0.45))
		for s in [-1.0, 1.0]:
			_b(b, Vector3(s * 0.12, 1.42, -0.16), Vector3(0.12, 0.14, 0.03), top.darkened(0.2))   # lapels
			_b(b, Vector3(s * 0.17, 1.02, -0.16), Vector3(0.1, 0.08, 0.02), top.darkened(0.3))    # pockets
	else:
		_b(b, Vector3(0, 1.08, -0.155), Vector3(0.2, 0.12, 0.02), top.darkened(0.2))  # chest logo
	_b(b, Vector3(0, 1.5, 0), Vector3(0.4, 0.08, 0.32), top.darkened(0.15))        # collar
	arm(b, look, -1.0, Vector3(-0.36, 1.46, 0))
	if right_arm:
		arm(b, look, 1.0, Vector3(0.36, 1.46, 0))
	head(b, look)


## One arm hanging from `shoulder`: sleeve, cuff, hand.
static func arm(b: StyleKit.Builder, look: Dictionary, side: float, shoulder := Vector3.ZERO) -> void:
	var top: Color = look.top
	_b(b, shoulder + Vector3(0, -0.27, 0), Vector3(0.15, 0.54, 0.18), top)
	_b(b, shoulder + Vector3(0, -0.52, 0), Vector3(0.16, 0.06, 0.19), top.darkened(0.25))
	_b(b, shoulder + Vector3(side * 0.005, -0.62, 0), Vector3(0.12, 0.14, 0.13), look.skin)
	_b(b, shoulder + Vector3(-side * 0.05, -0.6, -0.06), Vector3(0.04, 0.08, 0.05), look.skin.darkened(0.08))  # thumb


static func head(b: StyleKit.Builder, look: Dictionary) -> void:
	var skin: Color = look.skin
	var hair: Color = look.hair
	_b(b, Vector3(0, 1.56, 0), Vector3(0.16, 0.08, 0.16), skin)                     # neck
	_b(b, Vector3(0, 1.79, 0), Vector3(0.4, 0.42, 0.38), skin)
	for s in [-1.0, 1.0]:
		_b(b, Vector3(s * 0.205, 1.78, 0.02), Vector3(0.03, 0.1, 0.08), skin.darkened(0.08))   # ears
		_b(b, Vector3(s * 0.09, 1.81, -0.192), Vector3(0.08, 0.06, 0.02), Color("f4f4f4"))     # eye white
		_b(b, Vector3(s * 0.09 + s * 0.015, 1.81, -0.2), Vector3(0.04, 0.06, 0.02), Color("1a1024"))   # pupil
		_b(b, Vector3(s * 0.09, 1.875, -0.195), Vector3(0.1, 0.025, 0.02), hair.darkened(0.2)) # brow
	_b(b, Vector3(0, 1.74, -0.205), Vector3(0.06, 0.09, 0.04), skin.darkened(0.1))   # nose
	_b(b, Vector3(0, 1.66, -0.192), Vector3(0.12, 0.03, 0.02), Color("7a3b3b"))       # mouth
	if look.beard:
		_b(b, Vector3(0, 1.64, -0.17), Vector3(0.36, 0.14, 0.08), hair)
	match int(look.hair_style):
		0:          # short
			_b(b, Vector3(0, 2.02, 0.01), Vector3(0.42, 0.08, 0.4), hair)
			_b(b, Vector3(0, 1.88, 0.19), Vector3(0.42, 0.28, 0.04), hair)
			_b(b, Vector3(0.06, 1.96, -0.19), Vector3(0.26, 0.06, 0.03), hair)        # fringe
		1:          # long
			_b(b, Vector3(0, 2.02, 0.01), Vector3(0.44, 0.08, 0.42), hair)
			_b(b, Vector3(0, 1.72, 0.2), Vector3(0.44, 0.62, 0.05), hair)
			for s in [-1.0, 1.0]:
				_b(b, Vector3(s * 0.215, 1.78, 0.04), Vector3(0.04, 0.42, 0.3), hair)
			_b(b, Vector3(0, 1.96, -0.19), Vector3(0.4, 0.07, 0.03), hair)
		2:          # bun
			_b(b, Vector3(0, 2.02, 0.01), Vector3(0.42, 0.08, 0.4), hair)
			_b(b, Vector3(0, 1.88, 0.19), Vector3(0.42, 0.28, 0.04), hair)
			_b(b, Vector3(0, 2.1, 0.12), Vector3(0.16, 0.14, 0.16), hair)
		3:          # beanie with a turned-up band
			var hat: Color = look.scarf_col
			_b(b, Vector3(0, 2.04, 0.0), Vector3(0.44, 0.16, 0.42), hat)
			_b(b, Vector3(0, 1.95, 0.0), Vector3(0.45, 0.07, 0.43), hat.darkened(0.2))
		4:          # cap with a brim
			var cap: Color = look.scarf_col
			_b(b, Vector3(0, 2.03, 0.01), Vector3(0.43, 0.1, 0.41), cap)
			_b(b, Vector3(0, 1.98, -0.27), Vector3(0.3, 0.03, 0.16), cap.darkened(0.25))
		_:          # shaved
			_b(b, Vector3(0, 2.005, 0.01), Vector3(0.41, 0.02, 0.39), hair.lerp(skin, 0.5))
	if look.scarf:
		_b(b, Vector3(0, 1.52, 0), Vector3(0.44, 0.11, 0.35), look.scarf_col)
		_b(b, Vector3(0.1, 1.36, -0.17), Vector3(0.1, 0.24, 0.04), look.scarf_col)
