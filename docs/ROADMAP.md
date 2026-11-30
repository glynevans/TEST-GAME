# Camden hack game — roadmap (web-first)

The game ships first as an HTML5 build played in a browser, on desktop and on
phones. That decides a lot:

- **Renderer: Compatibility (WebGL 2).** Forward+ and Mobile do not run on the web.
- **Few draw calls.** Phones in a browser choke on hundreds of objects. Static
  scenery is merged into a few big meshes; every solid uses one vertex-colour
  toon material plus one outline material.
- **Few real lights.** Compatibility lights each mesh in extra passes, so glow
  comes from emissive colour; omni lights are rare.
- **Pure GDScript add-ons only at runtime.** GDExtensions need a web build of
  their native library.
- **Touch and keyboard from day one.** Every action has a key and an on-screen
  button; the camera orbits with a one-finger drag and zooms with a pinch.
- **Small downloads.** Keep textures tiny (flat colours do most of the work),
  keep audio short and compressed, and exclude unused add-ons from the export.

## Add-ons in the web build

| Add-on | Web build | Role |
|---|---|---|
| RoadGenerator | ✅ pure GDScript | Streets, AI lanes, traffic |
| Fennara | ✅ editor only (strips itself from exports) | AI assistant link to the editor |
| Voxel Tools | ❌ no web library | Not used at runtime. Voxel art comes in as plain meshes (see Stage 3) |
| Terrain3D | ⚠️ experimental web build | Only if a hill or canal bank really needs it; flat ground is cheaper |
| Terrainy, Lit, SmartShape2D, Godot MCP Toolkit | — | Off; exclude from export |

## Stages

### Stage 0 — project setup ✅ (revised)
Compatibility renderer, git, RoadGenerator on, unused add-ons off.
Next: a Web export preset that excludes `addons/zylann.voxel`, `addons/terrain_3d`,
`addons/terrainy`, `addons/lit`, `addons/rmsmartshape`, `addons/godot_mcp_toolkit`,
`road_demos`, `demo`, `Unity`, `Unreal Engine`, `tiles`, `tilemap`.

### Stage 1 — grey-box prototype ✅
Rotatable orthographic isometric camera, toon look with outlines and x-ray
cut-out, one Camden block with a traffic loop, hackable lights and cars.

### Stage 2 — hacking sandbox ✅
- Devices offer two hacks each (primary / secondary), with heat and chaos values.
- **Lights:** street lamps (overload, flicker), a junction box that blacks out the
  whole street, crossing lights.
- **Money:** cash machines spray notes, pedestrians' phones can be skimmed,
  market card readers can be drained. Cash pickups fly to the player.
- **Chaos:** car alarms, stalled or runaway cars, burst fire hydrants,
  pedestrians who panic and scatter.
- **Heat meter** that rises with noisy hacks and cools off; **wallet**; chaos score.
- **Touch controls:** virtual stick, hack buttons, target cycling, camera rotate,
  drag-to-orbit and pinch zoom. Lower graphics settings on phones.
- First web build tested in a browser, and served to phones on the home Wi-Fi.

### Stage 3 — scanner, interiors, detail, weapons and destruction (in progress)
Full plan: [STAGE3.md](STAGE3.md).
- **3a** ✅ Every building has a use, and pixel-art detail textures.
- **3b** ✅ Scanner app and building interiors.
- **3c** ✅ Appliances, wiring, doors, windows, going inside.
- Also done: solid buildings with a player silhouette, car theft, GTA-style HUD.
- **3d** ✅ Weapons and destruction.
  - Seven weapons, all owned from the start.
  - Cars that burn and explode into scorched wrecks.
  - People knocked down; breakable lamps, hydrants, glass and doors.
  - Wall craters: dents that never punch through, capped per building and per row.
  - Upper windows that break and stay dark after a blackout.
  - Bins, benches, bollards, phone boxes, market stalls and trees that break.
  - One shared, capped debris mesh; weapons balanced against cars.
- **3e** Better car controls (in progress).
  - ✅ Per-vehicle stats; grip and drift handling; speed-dependent steering;
    sliding along walls; body roll; handbrake, boost, skid marks, drift
    chaos; kerbs and pavements slow you; look-ahead driving camera; speedo
    and boost bar; touch BRAKE and BOOST.
  - Still to do: 3E.3 to 3E.5 and 3E.7 to 3E.9 (see STAGE_PROMPTS.md).
  - Handling:
    - A handbrake (Space) for skids and handbrake turns.
    - Real grip and drift, and body roll you can see.
    - Each vehicle handles differently: car, black cab, van, bus, motorbike.
  - Speed and steering:
    - Acceleration and top speed per vehicle, plus a short boost.
    - Steering that tightens at low speed and loosens at high speed.
    - Kerbs and pavements that bump and slow you.
  - Damage while driving:
    - Your car takes damage as you crash, with smoke, fire and explosions from 3d.
    - Doors and bumpers fall off.
  - Camera: looks ahead in the direction you're driving, and zooms out with speed.
  - Phone controls:
    - Accelerator and brake pedals on the right, and a steering stick on the left.
    - An option to steer by tilting the phone.
  - Extras:
    - Horn (H) to scatter people, and shooting out of the window while driving.
    - A car radio that changes the music.
  - Getting in and out:
    - Shorter enter and exit animations.
    - Getting out while moving rolls you onto the road.
- **3f** Cooler Camden.
  - Rail viaduct with trains, and Regent's Canal with its lock.
  - Neon signs, murals, rooftops, day and night, street life.
- **3g** Voxel art.
  - Character and props from MagicaVoxel.
  - A modular building kit.

### Stage 4 — world and consequences
- **Player health:** a health bar, getting hurt, and being knocked out or
  arrested, with our own names for those moments rather than copied ones.
  Respawn at a safe house with a cost.
- **Police tied to heat:**
  - Drones at 1–2 stars, patrol cars at 3, armed response at 4–5.
  - Car chases that use the 3e handling.
  - Escape by breaking line of sight, hiding inside, changing cars, or hacking
    traffic and CCTV.
- **Economy:**
  - Every weapon is owned from the start; money buys ammo, armour, scanner
    upgrades and hack upgrades.
  - Fences who buy stolen cars and intel.
- **More districts:** Camden Lock and the Stables Market, Regent's Canal, Chalk
  Farm and the Roundhouse. Load one district at a time to keep web memory low.
- **Missions:** missions and contacts (`dialogue-systems`), a phone UI with
  messages and a map, and unlockable hacks.
- **Saving:** save to the browser's local storage (`save-systems`).

### Stage 5 — polish and ship
- **Audio:**
  - Short compressed sound effects: guns, engines, alarms and hacks.
  - One music loop per district and the car radio.
  - Start audio on the first tap (browsers block it until then).
- **Game feel:** screen shake, hit-stop and glitch effects on hacks (`game-feel`).
- **Menus:** title screen, settings (graphics quality, controls, volume) and
  key rebinding.
- **Performance:** a pass on a real mid-range phone (`performance-optimization`).
- **Publish:** the HTML5 build on itch.io (`itch-publish`).

## How to check work
- `godot --headless --path . --script res://tools/tests/run_tests.gd` (logic tests)
- `godot --path . --script res://tools/capture_screens.gd` (screenshots in `logs/screens`)

## Real map: N7 0HR (done)

The level is now the real streets round N7 0HR (Camden Road, York Way,
Brecknock Road, Hilldrop Crescent, Camden Park Road, Rowstock Gardens...),
a 300 m square from OpenStreetMap. Map data (c) OpenStreetMap contributors,
ODbL; the credit is shown under the minimap.

- `tools/osm_to_map.py` turns an Overpass export into `data/n7_map.json`:
  road centre lines with widths, building footprints as oriented boxes that
  face their street and keep a pavement clear, parks and playgrounds.
- `StreetMap` loads it and builds a drive-on-the-left lane network joined
  at junctions; `LaneFollower` replaces the road plugin's agent for traffic.
- Pedestrians walk real pavements; main-road ground floors are shops, side
  streets are homes; lamps, trees, bins and crossings follow the kerbs.
- Shopfronts, devices and people are still invented from the seed.

### Real houses (done)

Each footprint gets a style from what OpenStreetMap says it is and where it
stands, matched against street-level reference:
- parade (Brecknock Road, York Way): shopfront between pilasters, painted
  or stock-brick flats above with hooded sashes, cornice, attic mansard
  with dormers where `roof:levels` says so. Shop types come from the real
  map (restaurant, grocer, barber, cafe, takeaway...); names are invented.
- villa (Camden Road, Hilldrop Crescent): white stucco, rusticated ground
  floor, columned porch up steps, bay, balustrade, hipped slate roof,
  front wall with gate piers and hedge.
- terrace: London stock brick, stucco ground floor, fanlight door, bay,
  white sashes, parapet and chimneys, railings.
- estate: brown brick council blocks, floor bands, window rows, sometimes
  deck-access walkways; also modern blocks and lock-up garages.
Fronts face the address street; a front that would open into a neighbour
is turned to a clear side. Long outlines are split into one unit per
house or shop. Smokers step out of bars, restaurants and cafes near you.
`tools/capture_views.gd` renders one of each style for checking.
