class_name InteriorBuilder
extends RefCounted
## Generates one floor of a building's interior from its BuildingData seed:
## rooms laid out by use, furnished from a prop library, hackable appliances
## as nodes, and (for scan level 3) the people inside as glowing silhouettes.
## Everything solid is merged into one mesh per floor.

const ApplianceScript := preload("res://scripts/scan/appliance.gd")
const T := StyleKit.Tile

## Prop recipes. Each part: [size, offset, colour key, tile, glow].
## Props sit on the floor with their back against +Z (the wall).
## "device" names an appliance and where it sits on the prop.
const PROPS := {
	"sofa": {"parts": [[Vector3(2.0, 0.45, 0.9), Vector3(0, 0.22, 0), "fabric", 0, 0.0],
		[Vector3(2.0, 0.55, 0.25), Vector3(0, 0.72, 0.33), "fabric", 0, 0.0],
		[Vector3(0.25, 0.35, 0.9), Vector3(-0.9, 0.55, 0), "fabric", 0, 0.0],
		[Vector3(0.25, 0.35, 0.9), Vector3(0.9, 0.55, 0), "fabric", 0, 0.0]]},
	"armchair": {"parts": [[Vector3(0.9, 0.45, 0.9), Vector3(0, 0.22, 0), "accent", 0, 0.0],
		[Vector3(0.9, 0.55, 0.22), Vector3(0, 0.72, 0.34), "accent", 0, 0.0]]},
	"tv": {"parts": [[Vector3(1.6, 0.5, 0.45), Vector3(0, 0.25, 0), "wood", T.BOARDS, 0.0],
		[Vector3(1.3, 0.75, 0.08), Vector3(0, 0.9, 0.1), "screen", 0, 0.6]],
		"device": ["tv", Vector3(0, 0.9, 0)]},
	"coffee_table": {"centre": true, "parts": [[Vector3(1.1, 0.35, 0.6), Vector3(0, 0.18, 0), "wood", T.BOARDS, 0.0]]},
	"rug": {"centre": true, "parts": [[Vector3(2.4, 0.02, 1.6), Vector3(0, 0.02, 0), "accent", T.CARPET, 0.0]]},
	"bed": {"parts": [[Vector3(1.5, 0.45, 2.0), Vector3(0, 0.22, -0.1), "white", 0, 0.0],
		[Vector3(1.5, 0.3, 1.2), Vector3(0, 0.5, -0.4), "fabric", 0, 0.0],
		[Vector3(1.6, 0.9, 0.15), Vector3(0, 0.45, 0.85), "wood", T.BOARDS, 0.0]]},
	"mattress": {"parts": [[Vector3(1.4, 0.25, 2.0), Vector3(0, 0.12, -0.1), "white", 0, 0.0],
		[Vector3(1.2, 0.08, 0.9), Vector3(0.1, 0.28, -0.4), "fabric", 0, 0.0]]},
	"wardrobe": {"parts": [[Vector3(1.2, 2.0, 0.6), Vector3(0, 1.0, 0), "wood", T.BOARDS, 0.0]]},
	"bookshelf": {"parts": [[Vector3(1.2, 1.9, 0.35), Vector3(0, 0.95, 0), "wood", T.BOARDS, 0.0],
		[Vector3(1.0, 0.25, 0.25), Vector3(0, 1.3, -0.04), "accent", 0, 0.0],
		[Vector3(1.0, 0.25, 0.25), Vector3(0, 0.7, -0.04), "fabric", 0, 0.0]]},
	"desk_pc": {"parts": [[Vector3(1.4, 0.75, 0.7), Vector3(0, 0.38, 0), "wood", T.BOARDS, 0.0],
		[Vector3(0.6, 0.4, 0.06), Vector3(0, 0.98, 0.15), "screen", 0, 0.7],
		[Vector3(0.5, 0.5, 0.5), Vector3(0.2, 0.25, -0.5), "dark", 0, 0.0]],
		"device": ["pc", Vector3(0, 1.0, 0.1)]},
	"plant": {"parts": [[Vector3(0.4, 0.4, 0.4), Vector3(0, 0.2, 0), "dark", 0, 0.0],
		[Vector3(0.7, 0.8, 0.7), Vector3(0, 0.8, 0), "leaf", 0, 0.0]]},
	"kitchen": {"parts": [[Vector3(2.4, 0.9, 0.65), Vector3(0, 0.45, 0), "white", T.WALL_TILES, 0.0],
		[Vector3(0.6, 0.05, 0.5), Vector3(-0.6, 0.93, 0), "metal", 0, 0.0],
		[Vector3(0.55, 0.06, 0.5), Vector3(0.65, 0.93, 0), "dark", 0, 0.0]]},
	"fridge": {"parts": [[Vector3(0.7, 1.8, 0.65), Vector3(0, 0.9, 0), "white", 0, 0.0]],
		"device": ["fridge", Vector3(0, 1.2, -0.2)]},
	"dining": {"centre": true, "parts": [[Vector3(1.4, 0.75, 0.9), Vector3(0, 0.38, 0), "wood", T.BOARDS, 0.0],
		[Vector3(0.45, 0.45, 0.45), Vector3(-0.5, 0.22, 0.75), "accent", 0, 0.0],
		[Vector3(0.45, 0.45, 0.45), Vector3(0.5, 0.22, -0.75), "accent", 0, 0.0]]},
	"bath": {"parts": [[Vector3(1.7, 0.55, 0.75), Vector3(0, 0.28, 0), "white", 0, 0.0]]},
	"toilet": {"parts": [[Vector3(0.45, 0.45, 0.6), Vector3(0, 0.22, 0), "white", 0, 0.0],
		[Vector3(0.45, 0.4, 0.2), Vector3(0, 0.6, 0.22), "white", 0, 0.0]]},
	"router": {"parts": [[Vector3(0.6, 0.8, 0.4), Vector3(0, 0.4, 0), "wood", 0, 0.0],
		[Vector3(0.35, 0.08, 0.25), Vector3(0, 0.84, 0), "dark", 0, 0.0],
		[Vector3(0.06, 0.06, 0.02), Vector3(0.1, 0.84, -0.13), "screen", 0, 1.0]],
		"device": ["router", Vector3(0, 0.9, 0)]},
	"crates": {"parts": [[Vector3(2.2, 0.8, 0.7), Vector3(0, 0.4, 0), "wood", T.BOARDS, 0.0],
		[Vector3(2.0, 0.35, 0.55), Vector3(0, 0.95, 0), "records", 0, 0.0]]},
	"decks": {"parts": [[Vector3(1.6, 0.95, 0.7), Vector3(0, 0.48, 0), "dark", 0, 0.0],
		[Vector3(0.5, 0.06, 0.5), Vector3(-0.4, 0.99, 0), "metal", 0, 0.0],
		[Vector3(0.5, 0.06, 0.5), Vector3(0.4, 0.99, 0), "metal", 0, 0.0]],
		"device": ["decks", Vector3(0, 1.0, 0)]},
	"till": {"parts": [[Vector3(2.0, 1.0, 0.7), Vector3(0, 0.5, 0), "wood", T.BOARDS, 0.0],
		[Vector3(0.45, 0.3, 0.35), Vector3(0.5, 1.15, 0), "dark", 0, 0.0],
		[Vector3(0.3, 0.18, 0.04), Vector3(0.5, 1.25, -0.18), "screen", 0, 0.7]],
		"device": ["till", Vector3(0.5, 1.2, 0)]},
	"shelf": {"parts": [[Vector3(2.2, 1.9, 0.45), Vector3(0, 0.95, 0), "metal", 0, 0.0],
		[Vector3(2.0, 0.3, 0.35), Vector3(0, 1.4, -0.04), "stock", 0, 0.0],
		[Vector3(2.0, 0.3, 0.35), Vector3(0, 0.8, -0.04), "stock2", 0, 0.0]]},
	"rail": {"parts": [[Vector3(2.2, 0.06, 0.06), Vector3(0, 1.6, -0.3), "metal", 0, 0.0],
		[Vector3(2.0, 1.0, 0.45), Vector3(0, 1.05, -0.3), "stock", 0, 0.0]]},
	"mannequin": {"centre": true, "parts": [[Vector3(0.4, 0.9, 0.3), Vector3(0, 1.1, 0), "stock2", 0, 0.0],
		[Vector3(0.25, 0.3, 0.25), Vector3(0, 1.75, 0), "white", 0, 0.0],
		[Vector3(0.08, 0.65, 0.08), Vector3(0, 0.33, 0), "metal", 0, 0.0]]},
	"tattoo_chair": {"centre": true, "parts": [[Vector3(0.8, 0.55, 1.9), Vector3(0, 0.45, 0), "dark", 0, 0.0],
		[Vector3(0.3, 1.5, 0.3), Vector3(0.8, 0.75, 0.6), "metal", 0, 0.0],
		[Vector3(0.4, 0.15, 0.4), Vector3(0.6, 1.6, 0.3), "warm", 0, 1.0]]},
	"guitar_wall": {"parts": [[Vector3(0.35, 1.0, 0.1), Vector3(-0.8, 1.6, 0.25), "accent", 0, 0.0],
		[Vector3(0.35, 1.0, 0.1), Vector3(0.0, 1.6, 0.25), "stock", 0, 0.0],
		[Vector3(0.35, 1.0, 0.1), Vector3(0.8, 1.6, 0.25), "stock2", 0, 0.0]]},
	"amp": {"parts": [[Vector3(0.9, 0.8, 0.5), Vector3(0, 0.4, 0), "dark", 0, 0.0],
		[Vector3(0.7, 0.45, 0.04), Vector3(0, 0.45, -0.26), "metal", T.CORRUGATED, 0.0]],
		"device": ["amp", Vector3(0, 0.8, 0)]},
	"drums": {"centre": true, "parts": [[Vector3(0.7, 0.5, 0.7), Vector3(0, 0.25, 0), "accent", 0, 0.0],
		[Vector3(0.45, 0.35, 0.45), Vector3(-0.6, 0.6, -0.3), "white", 0, 0.0],
		[Vector3(0.45, 0.35, 0.45), Vector3(0.6, 0.6, -0.3), "white", 0, 0.0]]},
	"arcade": {"parts": [[Vector3(0.75, 1.8, 0.75), Vector3(0, 0.9, 0), "accent", 0, 0.0],
		[Vector3(0.6, 0.45, 0.04), Vector3(0, 1.35, -0.39), "screen", 0, 0.8]],
		"device": ["arcade", Vector3(0, 1.4, 0)]},
	"cafe_table": {"centre": true, "parts": [[Vector3(0.8, 0.75, 0.8), Vector3(0, 0.38, 0), "wood", T.BOARDS, 0.0],
		[Vector3(0.4, 0.45, 0.4), Vector3(0, 0.22, 0.7), "accent", 0, 0.0],
		[Vector3(0.4, 0.45, 0.4), Vector3(0, 0.22, -0.7), "accent", 0, 0.0]]},
	"coffee_bar": {"parts": [[Vector3(2.4, 1.0, 0.7), Vector3(0, 0.5, 0), "wood", T.BOARDS, 0.0],
		[Vector3(0.6, 0.55, 0.45), Vector3(-0.6, 1.28, 0.05), "metal", 0, 0.0]],
		"device": ["coffee", Vector3(-0.6, 1.3, 0)]},
	"grill": {"parts": [[Vector3(2.4, 0.9, 0.7), Vector3(0, 0.45, 0), "metal", T.CORRUGATED, 0.0],
		[Vector3(0.3, 0.7, 0.3), Vector3(-0.6, 1.25, 0), "warm", 0, 0.8],
		[Vector3(0.7, 0.08, 0.5), Vector3(0.5, 0.94, 0), "dark", 0, 0.0]],
		"device": ["grill", Vector3(-0.6, 1.2, 0)]},
	"fryer": {"parts": [[Vector3(0.8, 1.0, 0.7), Vector3(0, 0.5, 0), "metal", 0, 0.0],
		[Vector3(0.6, 0.05, 0.5), Vector3(0, 1.02, 0), "warm", 0, 0.5]],
		"device": ["fryer", Vector3(0, 1.1, 0)]},
	"bar": {"parts": [[Vector3(3.0, 1.1, 0.7), Vector3(0, 0.55, 0), "wood", T.BOARDS, 0.0],
		[Vector3(0.1, 0.5, 0.1), Vector3(-0.6, 1.35, 0), "metal", 0, 0.0],
		[Vector3(0.1, 0.5, 0.1), Vector3(-0.2, 1.35, 0), "metal", 0, 0.0],
		[Vector3(2.8, 1.4, 0.3), Vector3(0, 1.9, 0.5), "stock", 0, 0.0]]},
	"jukebox": {"parts": [[Vector3(0.9, 1.5, 0.6), Vector3(0, 0.75, 0), "accent", 0, 0.0],
		[Vector3(0.7, 0.5, 0.04), Vector3(0, 1.1, -0.31), "warm", 0, 0.9]],
		"device": ["jukebox", Vector3(0, 1.2, 0)]},
	"fruit_machine": {"parts": [[Vector3(0.8, 1.8, 0.7), Vector3(0, 0.9, 0), "dark", 0, 0.0],
		[Vector3(0.6, 0.5, 0.04), Vector3(0, 1.3, -0.36), "screen", 0, 0.9]],
		"device": ["fruit_machine", Vector3(0, 1.3, 0)]},
	"counter": {"parts": [[Vector3(3.0, 1.1, 0.7), Vector3(0, 0.55, 0), "white", T.RENDER, 0.0],
		[Vector3(3.0, 0.9, 0.05), Vector3(0, 1.55, -0.3), "glass", 0, 0.0]]},
	"safe": {"parts": [[Vector3(1.0, 1.2, 0.8), Vector3(0, 0.6, 0), "metal", 0, 0.0],
		[Vector3(0.3, 0.3, 0.04), Vector3(0, 0.7, -0.41), "dark", 0, 0.0]],
		"device": ["safe", Vector3(0, 0.8, 0)]},
	"server": {"parts": [[Vector3(0.7, 2.0, 0.8), Vector3(0, 1.0, 0), "dark", 0, 0.0],
		[Vector3(0.6, 1.6, 0.04), Vector3(0, 1.0, -0.41), "screen", T.SHUTTER, 0.6]],
		"device": ["server", Vector3(0, 1.4, 0)]},
	"mining_rig": {"parts": [[Vector3(1.4, 1.2, 0.6), Vector3(0, 0.6, 0), "metal", 0, 0.0],
		[Vector3(1.2, 0.9, 0.5), Vector3(0, 0.65, 0), "screen", T.CORRUGATED, 0.5]],
		"device": ["mining_rig", Vector3(0, 1.0, 0)]},
	"office_desk": {"centre": true, "parts": [[Vector3(1.6, 0.75, 0.8), Vector3(0, 0.38, 0), "white", 0, 0.0],
		[Vector3(0.55, 0.38, 0.05), Vector3(0, 1.0, 0.2), "screen", 0, 0.7],
		[Vector3(0.5, 0.5, 0.5), Vector3(0, 0.25, -0.6), "dark", 0, 0.0]],
		"device": ["pc", Vector3(0, 1.0, 0.1)]},
	"printer": {"parts": [[Vector3(0.7, 0.9, 0.6), Vector3(0, 0.45, 0), "white", 0, 0.0],
		[Vector3(0.5, 0.25, 0.45), Vector3(0, 1.0, 0), "dark", 0, 0.0]],
		"device": ["printer", Vector3(0, 1.0, 0)]},
	"boxes": {"parts": [[Vector3(0.8, 0.6, 0.8), Vector3(-0.5, 0.3, 0), "wood", T.BOARDS, 0.0],
		[Vector3(0.8, 0.6, 0.8), Vector3(0.4, 0.3, 0.1), "wood", T.BOARDS, 0.0],
		[Vector3(0.7, 0.5, 0.7), Vector3(-0.1, 0.85, 0.05), "wood", T.BOARDS, 0.0]]},
	"beanbag": {"centre": true, "parts": [[Vector3(0.9, 0.5, 0.9), Vector3(0, 0.25, 0), "accent", 0, 0.0]]},
	"pizza_boxes": {"centre": true, "parts": [[Vector3(0.45, 0.25, 0.45), Vector3(0, 0.12, 0), "wood", 0, 0.0]]},
	"stairs": {"parts": [[Vector3(1.0, 0.5, 0.8), Vector3(0, 0.25, -1.2), "wood", T.FLOORBOARDS, 0.0],
		[Vector3(1.0, 1.0, 0.8), Vector3(0, 0.5, -0.4), "wood", T.FLOORBOARDS, 0.0],
		[Vector3(1.0, 1.5, 0.8), Vector3(0, 0.75, 0.4), "wood", T.FLOORBOARDS, 0.0]]},
	"speaker": {"parts": [[Vector3(0.5, 0.4, 0.4), Vector3(0, 0.2, 0), "dark", 0, 0.0]],
		"device": ["speaker", Vector3(0, 0.4, 0)]},
	"fuse_box": {"parts": [[Vector3(0.6, 0.8, 0.2), Vector3(0, 1.6, 0.3), "metal", T.CORRUGATED, 0.0],
		[Vector3(0.12, 0.12, 0.03), Vector3(0.15, 1.8, 0.19), "warm", 0, 1.0]],
		"device": ["fuse_box", Vector3(0, 1.6, 0.2)]},
	"alarm_panel": {"parts": [[Vector3(0.35, 0.45, 0.08), Vector3(0, 1.5, 0.36), "white", 0, 0.0],
		[Vector3(0.22, 0.12, 0.02), Vector3(0, 1.6, 0.31), "screen", 0, 0.8]],
		"device": ["alarm_panel", Vector3(0, 1.5, 0.3)]},
	"cctv": {"parts": [[Vector3(0.5, 0.15, 0.4), Vector3(0, 1.2, 0.1), "dark", 0, 0.0],
		[Vector3(0.06, 0.06, 0.02), Vector3(0.18, 1.22, -0.11), "heat", 0, 1.0]],
		"device": ["cctv", Vector3(0, 1.3, 0)]},
}

## What goes in each kind of room: wall props, then centre props.
const ROOMS := {
	"front_room": {"floor": T.FLOORBOARDS, "wall": ["sofa", "tv", "bookshelf", "plant", "router"], "centre": ["rug", "coffee_table"]},
	"kitchen": {"floor": T.CHECKER, "wall": ["kitchen", "fridge", "speaker"], "centre": ["dining"]},
	"hall": {"floor": T.FLOORBOARDS, "wall": ["stairs", "fuse_box", "alarm_panel"], "centre": []},
	"bedroom": {"floor": T.CARPET, "wall": ["bed", "wardrobe", "desk_pc"], "centre": []},
	"bathroom": {"floor": T.WALL_TILES, "wall": ["bath", "toilet"], "centre": []},
	"living": {"floor": T.FLOORBOARDS, "wall": ["sofa", "tv", "plant", "router"], "centre": ["rug"]},
	"store": {"floor": T.CONCRETE, "wall": ["fuse_box", "boxes", "alarm_panel", "cctv", "shelf"], "centre": []},
	"back_kitchen": {"floor": T.WALL_TILES, "wall": ["fuse_box", "kitchen", "alarm_panel", "fridge", "cctv"], "centre": []},
	"back_office": {"floor": T.CARPET, "wall": ["fuse_box", "safe", "alarm_panel", "server", "cctv", "desk_pc"], "centre": []},
	"office": {"floor": T.CARPET, "wall": ["printer", "server", "router", "plant"], "centre": ["office_desk", "office_desk", "office_desk", "office_desk"]},
	"function_room": {"floor": T.FLOORBOARDS, "wall": ["bar", "speaker"], "centre": ["cafe_table", "cafe_table", "cafe_table"]},
	"rehearsal": {"floor": T.CARPET, "wall": ["amp", "amp", "guitar_wall", "boxes"], "centre": ["drums"]},
	# shop floors by use
	"shop_records": {"floor": T.FLOORBOARDS, "wall": ["crates", "crates", "decks", "till"], "centre": ["crates"]},
	"shop_vinyl": {"floor": T.FLOORBOARDS, "wall": ["crates", "decks", "till", "crates"], "centre": []},
	"shop_takeaway": {"floor": T.CHECKER, "wall": ["grill", "fryer", "till", "fridge"], "centre": ["cafe_table"]},
	"shop_tattoo": {"floor": T.CHECKER, "wall": ["till", "bookshelf", "speaker"], "centre": ["tattoo_chair", "tattoo_chair"]},
	"shop_piercing": {"floor": T.CHECKER, "wall": ["till", "shelf"], "centre": ["tattoo_chair"]},
	"shop_vintage": {"floor": T.FLOORBOARDS, "wall": ["rail", "rail", "till", "shelf"], "centre": ["mannequin", "mannequin"]},
	"shop_cafe": {"floor": T.CHECKER, "wall": ["coffee_bar", "fridge", "router"], "centre": ["cafe_table", "cafe_table", "cafe_table"]},
	"shop_pub": {"floor": T.FLOORBOARDS, "wall": ["bar", "jukebox", "fruit_machine"], "centre": ["cafe_table", "cafe_table", "cafe_table"]},
	"shop_bank": {"floor": T.CARPET, "wall": ["counter", "plant", "router"], "centre": []},
	"shop_guitars": {"floor": T.FLOORBOARDS, "wall": ["guitar_wall", "guitar_wall", "amp", "till"], "centre": ["amp"]},
	"shop_comics": {"floor": T.FLOORBOARDS, "wall": ["bookshelf", "bookshelf", "arcade", "till"], "centre": ["shelf"]},
	"shop_restaurant": {"floor": T.CHECKER, "wall": ["bar", "fridge", "till"], "centre": ["cafe_table", "cafe_table", "cafe_table", "cafe_table"]},
	"shop_grocer": {"floor": T.CHECKER, "wall": ["shelf", "shelf", "fridge", "till"], "centre": ["shelf"]},
	"shop_barber": {"floor": T.CHECKER, "wall": ["till", "shelf", "speaker"], "centre": ["tattoo_chair", "tattoo_chair"]},
	"shop_bets": {"floor": T.CARPET, "wall": ["counter", "arcade", "fruit_machine", "fruit_machine"], "centre": []},
	"shop_cleaners": {"floor": T.CHECKER, "wall": ["rail", "rail", "counter"], "centre": []},
	"shop_cowork": {"floor": T.CARPET, "wall": ["coffee_bar", "printer", "router"], "centre": ["office_desk", "office_desk"]},
}

## Extra props and swaps per variant, so two houses of the same kind differ.
const VARIANT_TWEAKS := {
	"student flat-share": {"add": ["beanbag", "pizza_boxes", "desk_pc", "pizza_boxes"], "swap": {"bed": "mattress"}},
	"posh renovation": {"add": ["plant", "armchair"], "swap": {}},
	"family home": {"add": ["armchair"], "swap": {}},
	"messy bedsit": {"add": ["pizza_boxes", "pizza_boxes"], "swap": {"bed": "mattress", "sofa": "beanbag"}},
	"crypto flat": {"add": ["mining_rig", "mining_rig", "mining_rig"], "swap": {"bookshelf": "server"}},
	"tidy flat": {"add": ["plant"], "swap": {}},
	"punk": {"add": ["amp"], "swap": {}},
	"DJ shop": {"add": ["decks"], "swap": {}},
	"call centre": {"add": ["office_desk", "office_desk"], "swap": {}},
}

## Palettes per variant (fabric, accent, wood, stock...).
const PALETTES := {
	"default": {"fabric": Color("5c6bc0"), "accent": Color("ff8c42"), "wood": Color("a1887f")},
	"posh renovation": {"fabric": Color("d7ccc8"), "accent": Color("2e7d6b"), "wood": Color("6d4c41")},
	"student flat-share": {"fabric": Color("8e24aa"), "accent": Color("fdd835"), "wood": Color("bcaaa4")},
	"messy bedsit": {"fabric": Color("795548"), "accent": Color("9e9d24"), "wood": Color("8d6e63")},
	"crypto flat": {"fabric": Color("263238"), "accent": Color("00e5ff"), "wood": Color("455a64")},
	"family home": {"fabric": Color("c0644a"), "accent": Color("ffd23f"), "wood": Color("a1887f")},
	"punk": {"fabric": Color("1a1024"), "accent": Color("ff3355"), "wood": Color("5d4037")},
}

const COLOURS := {
	"white": Color("eeeae4"), "metal": Color("9aa3ad"), "dark": Color("2d2a3e"),
	"screen": Color("7ff3ff"), "warm": Color("ffb35c"), "leaf": Color("4caf50"), "heat": Color("ff3355"),
	"glass": Color("bfe9ff"), "records": Color("1a1024"), "stock": Color("ff5d8f"),
	"stock2": Color("4cc9f0"), "person": Color("7ff3ff"),
}


## Build floor `floor_i` of `b`. Returns a Node3D placed at the lot, with
## metadata "props" (names placed) and child Appliance nodes.
static func build(b: BuildingData, floor_i: int) -> Node3D:
	var rng := RandomNumberGenerator.new()
	rng.seed = b.seed + floor_i * 7919
	var root := Node3D.new()
	root.name = "Interior_%d" % floor_i
	root.transform = b.lot
	var mesh := StyleKit.Builder.new()
	var placed: Array[String] = []
	var y0 := BuildingData.floor_base(floor_i)
	var wall_h := BuildingData.floor_top(floor_i) - y0 - 0.5
	var hw := b.width * 0.5 - 0.3
	var z0 := b.front_z() + 0.3
	var z1 := -b.front_z() - 0.3
	var pal := _palette(b, rng)

	for room: Dictionary in _plan(b, floor_i, hw, z0, z1):
		var r: Rect2 = room.rect
		var kind: String = room.kind
		var spec: Dictionary = ROOMS[kind]
		# Floor slab.
		mesh.box(Transform3D(Basis(), Vector3(r.get_center().x, y0 + 0.04, r.get_center().y)),
			Vector3(r.size.x - 0.05, 0.08, r.size.y - 0.05), pal.floor, 0.0, true, spec.floor)
		var walls: Array = spec.wall.duplicate()
		var centre: Array = spec.centre.duplicate()
		if room.get("main", false):
			_apply_variant(b, walls, centre)
		_place_wall_props(root, mesh, b, walls, r, y0, pal, rng, placed)
		_place_centre_props(root, mesh, b, centre, r, y0, pal, rng, placed)
	root.set_meta("building", b.index)
	root.set_meta("floor", floor_i)

	# Partition walls between rooms.
	for wall: Array in _partitions(b, floor_i, hw, z0, z1):
		var a: Vector2 = wall[0]
		var c: Vector2 = wall[1]
		var mid := (a + c) * 0.5
		var size := Vector3(maxf(absf(c.x - a.x), 0.15), wall_h, maxf(absf(c.y - a.y), 0.15))
		mesh.box(Transform3D(Basis(), Vector3(mid.x, y0 + wall_h * 0.5, mid.y)), size, pal.wall, 0.0, true, T.RENDER)

	var solid := mesh.flush_to(root, "Rooms")
	if solid:
		solid.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# People inside, as cyan silhouettes (shown at scan level 3).
	var people := StyleKit.Builder.new()
	var count := b.occupants if floor_i == 0 else (b.occupants + floor_i) % 3
	for i in count:
		var px := rng.randf_range(-hw + 0.6, hw - 0.6)
		var pz := rng.randf_range(z0 + 0.8, z1 - 0.8)
		var t := Transform3D(Basis(Vector3.UP, rng.randf() * TAU), Vector3(px, y0, pz))
		people.box(t * Transform3D(Basis(), Vector3(0, 0.45, 0)), Vector3(0.45, 0.9, 0.3), COLOURS.person, 1.0)
		people.box(t * Transform3D(Basis(), Vector3(0, 1.15, 0)), Vector3(0.55, 0.6, 0.35), COLOURS.person, 1.0)
		people.box(t * Transform3D(Basis(), Vector3(0, 1.65, 0)), Vector3(0.38, 0.38, 0.38), COLOURS.person, 1.0)
	var people_mi := people.flush_to(root, "People")
	if people_mi:
		people_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.set_meta("props", placed)
	root.set_meta("people", count)
	return root


## Rooms for a floor, as [{kind, rect (x/z in lot space), main}].
static func _plan(b: BuildingData, floor_i: int, hw: float, z0: float, z1: float) -> Array:
	var split := lerpf(z0, z1, 0.6)
	if floor_i == 0:
		if b.use == "house":
			var hall_side := 1.0 if b.seed % 2 == 0 else -1.0
			var hall_x := hall_side * (hw - 0.7)
			var inner := Rect2(Vector2(-hw, z0), Vector2(b.width - 0.6 - 1.4, z1 - z0))
			if hall_side < 0:
				inner.position.x = -hw + 1.4
			return [
				{"kind": "hall", "rect": Rect2(Vector2(hall_x - 0.7, z0), Vector2(1.4, z1 - z0))},
				{"kind": "front_room", "rect": Rect2(inner.position, Vector2(inner.size.x, split - z0)), "main": true},
				{"kind": "kitchen", "rect": Rect2(Vector2(inner.position.x, split), Vector2(inner.size.x, z1 - split))},
			]
		var back := "store"
		match b.use:
			"takeaway", "cafe", "pub", "restaurant":
				back = "back_kitchen"
			"bank", "cowork":
				back = "back_office"
		return [
			{"kind": "shop_" + b.use, "rect": Rect2(Vector2(-hw, z0), Vector2(hw * 2.0, split - z0)), "main": true},
			{"kind": back, "rect": Rect2(Vector2(-hw, split), Vector2(hw * 2.0, z1 - split))},
		]
	match b.upper_use():
		"office":
			return [{"kind": "office", "rect": Rect2(Vector2(-hw, z0), Vector2(hw * 2.0, z1 - z0)), "main": true}]
		"function_room":
			return [{"kind": "function_room", "rect": Rect2(Vector2(-hw, z0), Vector2(hw * 2.0, z1 - z0))}]
		"rehearsal":
			return [{"kind": "rehearsal", "rect": Rect2(Vector2(-hw, z0), Vector2(hw * 2.0, z1 - z0))}]
		"home":
			var bath_w := minf(2.6, hw)
			return [
				{"kind": "bedroom", "rect": Rect2(Vector2(-hw, z0), Vector2(hw * 2.0, split - z0)), "main": true},
				{"kind": "bathroom", "rect": Rect2(Vector2(-hw, split), Vector2(bath_w, z1 - split))},
				{"kind": "bedroom", "rect": Rect2(Vector2(-hw + bath_w, split), Vector2(hw * 2.0 - bath_w, z1 - split))},
			]
	# Flats: living room at the front, bedroom behind.
	return [
		{"kind": "living", "rect": Rect2(Vector2(-hw, z0), Vector2(hw * 2.0, split - z0)), "main": true},
		{"kind": "bedroom", "rect": Rect2(Vector2(-hw, split), Vector2(hw * 2.0, z1 - split))},
	]


## Partition wall segments [from, to] in lot x/z, with door gaps.
static func _partitions(b: BuildingData, floor_i: int, hw: float, z0: float, z1: float) -> Array:
	var split := lerpf(z0, z1, 0.6)
	var out := []
	var open_plan := floor_i > 0 and b.upper_use() in ["office", "function_room", "rehearsal"]
	if open_plan:
		return out
	# Front/back split with a 1.2 m doorway.
	var door_x := hw * 0.4 * (1.0 if b.seed % 3 == 0 else -1.0)
	out.append([Vector2(-hw, split), Vector2(door_x - 0.6, split)])
	out.append([Vector2(door_x + 0.6, split), Vector2(hw, split)])
	if floor_i == 0 and b.use == "house":
		var hall_side := 1.0 if b.seed % 2 == 0 else -1.0
		var x := hall_side * (hw - 1.4)
		out.append([Vector2(x, z0), Vector2(x, lerpf(z0, z1, 0.3))])
		out.append([Vector2(x, lerpf(z0, z1, 0.45)), Vector2(x, z1)])
	return out


static func _apply_variant(b: BuildingData, walls: Array, centre: Array) -> void:
	var tweak: Dictionary = VARIANT_TWEAKS.get(b.variant, {})
	if tweak.is_empty():
		return
	for i in walls.size():
		walls[i] = tweak.swap.get(walls[i], walls[i])
	for i in centre.size():
		centre[i] = tweak.swap.get(centre[i], centre[i])
	for extra: String in tweak.add:
		if PROPS[extra].get("centre", false):
			centre.append(extra)
		else:
			walls.append(extra)


static func _palette(b: BuildingData, rng: RandomNumberGenerator) -> Dictionary:
	var base: Dictionary = PALETTES.get(b.variant, PALETTES.default).duplicate()
	base.floor = Color("d7c4a8")
	base.wall = Color.from_hsv(rng.randf(), 0.15, 0.93)
	return base


static func _colour(key: String, pal: Dictionary) -> Color:
	if pal.has(key):
		return pal[key]
	return COLOURS.get(key, Color.MAGENTA)


## Line wall props up along the room's back wall, then its side walls.
static func _place_wall_props(root: Node3D, mesh: StyleKit.Builder, b: BuildingData, names: Array,
		r: Rect2, y0: float, pal: Dictionary, rng: RandomNumberGenerator, placed: Array[String]) -> void:
	var slots := []
	var x := r.position.x + 1.3
	while x < r.end.x - 1.0:
		slots.append(Transform3D(Basis(), Vector3(x, y0, r.end.y - 0.5)))   # back wall, facing front
		x += 2.5
	var z := r.end.y - 1.6
	while z > r.position.y + 1.4:
		# Backs against the side walls: -90 degrees turns +Z to -X, +90 to +X.
		slots.append(Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(r.position.x + 0.5, y0, z)))
		slots.append(Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(r.end.x - 0.5, y0, z)))
		z -= 2.3
	# Last resort: backs against the room's front wall (a partition, or the
	# shopfront), so wall-mounted kit like fuse boxes always finds a spot.
	x = r.position.x + 1.0
	while x < r.end.x - 0.6:
		slots.append(Transform3D(Basis(Vector3.UP, PI), Vector3(x, y0, r.position.y + 0.4)))
		x += 1.6
	for i in mini(names.size(), slots.size()):
		_place(root, mesh, b, names[i], slots[i], pal, placed)


static func _place_centre_props(root: Node3D, mesh: StyleKit.Builder, b: BuildingData, names: Array,
		r: Rect2, y0: float, pal: Dictionary, rng: RandomNumberGenerator, placed: Array[String]) -> void:
	var inner := r.grow(-1.6)
	if inner.size.x <= 0.0 or inner.size.y <= 0.0:
		return
	var n := names.size()
	for i in n:
		var fx := (i + 0.5) / n
		var p := Vector3(lerpf(inner.position.x, inner.end.x, fx), y0,
			inner.get_center().y + rng.randf_range(-inner.size.y * 0.3, inner.size.y * 0.3))
		_place(root, mesh, b, names[i], Transform3D(Basis(Vector3.UP, rng.randf_range(-0.3, 0.3)), p), pal, placed)


static func _place(root: Node3D, mesh: StyleKit.Builder, b: BuildingData, name: String, at: Transform3D,
		pal: Dictionary, placed: Array[String]) -> void:
	var prop: Dictionary = PROPS[name]
	for part: Array in prop.parts:
		mesh.box(at * Transform3D(Basis(), part[1]), part[0], _colour(part[2], pal), part[4], true, part[3])
	placed.append(name)
	if prop.has("device"):
		var dev: Node3D = ApplianceScript.new()
		dev.kind = prop.device[0]
		dev.building = b
		dev.transform = at * Transform3D(Basis(), prop.device[1])
		root.add_child(dev)
