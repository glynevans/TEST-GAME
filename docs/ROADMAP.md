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

### Stage 3 — scanner, interiors, detail, weapons and destruction (next)
Full plan: [STAGE3.md](STAGE3.md).
- **3a** Every building knows its use (house, flat, record shop, pub, bank...);
  pixel-art detail textures on the voxels from one small atlas.
- **3b** Scanner app: with it open, and a high enough scan level, see into
  buildings; interiors match the building's use, with variants.
- **3c** Hack appliances and internal wiring; hack doors, shutters and windows;
  walk inside buildings.
- **3d** Weapons and voxel destruction of cars, props, glass and facades.
- **3e** Cooler Camden: rail viaduct and trains, the canal and lock, neon and
  murals, rooftops, day and night, street life.
- **3f** Voxel art: MagicaVoxel character, props and a modular building kit.

### Stage 4 — world and consequences
- Police response tied to heat (drones, then officers), escape and hide.
- More districts: Camden Lock and the Stables Market, Regent's Canal, Chalk
  Farm and the Roundhouse. Load one district at a time to keep web memory low.
- Missions and contacts (`dialogue-systems`), a phone UI, unlockable hacks.
- Save to the browser's local storage (`save-systems`).

### Stage 5 — polish and ship
- Audio: short compressed SFX, one music loop per district; start audio on the
  first tap (browsers block it until then).
- Game feel: screen shake, hit-stop and glitch effects on hacks (`game-feel`).
- Performance pass on a real mid-range phone (`performance-optimization`).
- Publish the HTML5 build on itch.io (`itch-publish`).

## How to check work
- `godot --headless --path . --script res://tools/tests/run_tests.gd` (logic tests)
- `godot --path . --script res://tools/capture_screens.gd` (screenshots in `logs/screens`)
