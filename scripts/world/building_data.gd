class_name BuildingData
extends RefCounted
## What a building is, independent of how it's drawn. The exterior is built
## from this now; interiors (Stage 3b) are generated from the same record
## and seed only when the scanner needs them.

## Ground-floor uses. Upper floors are flats, offices or storage (see upper_use).
const USES := {
	"house":   {"sign": "",        "facade": "brick",  "upper": "home",   "weight": 5},
	"records": {"sign": "RECORDS", "facade": "render", "upper": "flat",   "weight": 2},
	"vinyl":   {"sign": "VINYL",   "facade": "render", "upper": "flat",   "weight": 1},
	"takeaway": {"sign": "",       "facade": "render", "upper": "flat",   "weight": 2,
		"names": ["KEBAB", "NOODLES", "FRIED", "PIZZA"]},
	"tattoo":  {"sign": "TATTOO",  "facade": "brick",  "upper": "flat",   "weight": 1},
	"piercing": {"sign": "PIERCING", "facade": "render", "upper": "flat", "weight": 1},
	"vintage": {"sign": "",        "facade": "render", "upper": "flat",   "weight": 2,
		"names": ["VINTAGE", "THRIFT", "RETRO"]},
	"cafe":    {"sign": "CAFE",    "facade": "render", "upper": "flat",   "weight": 2},
	"pub":     {"sign": "",        "facade": "brick",  "upper": "function_room", "weight": 1,
		"names": ["THE RAVEN", "THE LOCKKEEPER", "THE BLACK CAT", "THE STAR"]},
	"bank":    {"sign": "",        "facade": "render", "upper": "office", "weight": 1,
		"names": ["NORTHBANK", "LUCKY 7s BETS"]},
	"guitars": {"sign": "GUITARS", "facade": "brick",  "upper": "rehearsal", "weight": 1},
	"comics":  {"sign": "COMICS",  "facade": "render", "upper": "flat",   "weight": 1},
	"cowork":  {"sign": "",        "facade": "render", "upper": "office", "weight": 1,
		"names": ["HUB N7", "DESKSPACE"]},
	# Uses taken from the real map's shop types (weight 0: never rolled at
	# random). The names are made up.
	"restaurant": {"sign": "", "facade": "render", "upper": "flat", "weight": 0,
		"names": ["OLIVE & EMBER", "CASA VERDE", "THE GRILL ROOM", "GOLDEN LANTERN", "MEZE BAR"]},
	"grocer":  {"sign": "", "facade": "render", "upper": "flat", "weight": 0,
		"names": ["CORNER MART", "FRESH & GO", "FOOD & WINE", "DAILY STORE", "OPEN LATE"]},
	"barber":  {"sign": "", "facade": "render", "upper": "flat", "weight": 0,
		"names": ["FADE HOUSE", "SHARP CUTS", "CHOP SHOP", "GLOW STUDIO"]},
	"bets":    {"sign": "", "facade": "render", "upper": "office", "weight": 0,
		"names": ["ODDS ON", "LUCKY 7s"]},
	"cleaners": {"sign": "", "facade": "render", "upper": "flat", "weight": 0,
		"names": ["PRESSED", "SPOTLESS", "KEYS & HEELS"]},
}

## Interior variants per use; 3b picks one by seed.
const VARIANTS := {
	"house": ["family home", "student flat-share", "posh renovation"],
	"flat": ["tidy flat", "messy bedsit", "crypto flat"],
	"office": ["startup", "call centre"],
	"records": ["indie", "punk", "DJ shop"],
}

var use := "house"
## Look, from the real map: parade, villa, terrace, estate, modern, garage.
var style := "terrace"
var roof_levels := 0                ## 1 = attic storey (mansard + dormers)
var tile_override := -1
var variant := ""
var sign_text := ""
var seed := 0
var floors := 1
var width := 8.0
var depth := 10.0
var height := 10.0
var lot := Transform3D.IDENTITY     # centre of the footprint; local -Z faces the street
var occupants := 0                  # people inside (seen at scan level 3)
var doors: Array[Transform3D] = []  # local to the lot
var windows: Array[Transform3D] = []

# --- runtime state (Stage 3c) ---------------------------------------------
var index := -1                     # position in the level's building list
var body: StaticBody3D              # the exterior collider (off while inside)
var locked := true                  # front door / shop doors
var shuttered := false              # shop roller shutter down
var window_open := false            # a window latch has been hacked open
var alarm_armed := true             # entering while armed sets it off
var cctv_on := true                 # recording: hacks inside cost more heat
var powered := true                 # street supply (junction box blackout)
var overloaded := false             # fuse box blown: appliances dead

# --- destruction (Stage 3d) -------------------------------------------------
var row: RowMesh                    # merged mesh this building is part of
var lit_row: RowMesh                # its lit-windows mesh
var facade_colour := Color.WHITE
var facade_dmg: Damageable          # upper facade hit area (windows)
var window_entries: Array = []      # [RowMesh, record index, lot-local pos, broken]
var craters: Array = []             # [face (-1 front / 1 back), u, v]
var wall_marks := 0
var wall_hp := 260.0                # blasts and crashes wear this down
var breached := false               # wall blown open: hollow shell, walk in
var breach_face := -1.0
var breach_u := 0.0


func appliances_live() -> bool:
	return powered and not overloaded


func can_enter() -> bool:
	return window_open or (not locked and not shuttered)


func front_z() -> float:
	return -depth * 0.5


## Floor 0 is the tall ground floor (shopfront + sign); upper floors are 3.2 m.
static func floor_base(i: int) -> float:
	return 0.0 if i == 0 else 4.0 + (i - 1) * 3.2


static func floor_top(i: int) -> float:
	return 4.0 if i == 0 else floor_base(i) + 3.2


## Number of floors that fit under this building's height (matches the
## rows of windows on the facade).
static func floors_for_height(h: float) -> int:
	var n := 1
	var y := 5.6
	while y < h - 1.6:
		n += 1
		y += 3.2
	return n


func is_shop() -> bool:
	return use != "house"


func upper_use() -> String:
	return USES[use].upper


func facade_tile() -> int:
	if tile_override >= 0:
		return tile_override
	return StyleKit.Tile.BRICK if USES[use].facade == "brick" else StyleKit.Tile.RENDER


## Pick a weighted-random use and fill in the derived fields.
static func roll(rng: RandomNumberGenerator, w: float, d: float, h: float, force_use := "") -> BuildingData:
	var b := BuildingData.new()
	var total := 0
	for key: String in USES:
		total += USES[key].weight
	var pick := rng.randi() % total
	for key: String in USES:
		pick -= USES[key].weight
		if pick < 0:
			b.use = key
			break
	if force_use != "":
		b.use = force_use
	var info: Dictionary = USES[b.use]
	b.sign_text = info.sign
	if info.has("names"):
		b.sign_text = info.names[rng.randi() % info.names.size()]
	b.seed = rng.randi()
	b.width = w
	b.depth = d
	b.height = h
	b.floors = floors_for_height(h)
	b.occupants = b.seed % 5
	# Shops trade with the door open; homes and banks lock up; only some
	# places bother with an alarm.
	b.locked = b.use in ["house", "bank"]
	b.alarm_armed = b.use in ["bank", "records", "guitars"] or b.seed % 3 == 0
	var vkey := b.use if VARIANTS.has(b.use) else b.upper_use()
	if VARIANTS.has(vkey):
		b.variant = VARIANTS[vkey][b.seed % VARIANTS[vkey].size()]
	return b
