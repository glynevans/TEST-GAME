# Remaining stages as prompts for an AI coding assistant

Each section below is written to be pasted into another AI as a task. Paste the
**shared context** first, then one section. Do the sections in order: later
ones build on earlier ones.

---

## Shared context (paste this before every prompt)

You are working on a Godot 4.7 game written in GDScript, in the folder
`TEST GAME`. It is an isometric, stylised voxel game set in Camden, London:
the player hacks the city, steals cars, and causes chaos. It ships as a
**web build** (HTML5) played on desktop and on phones.

Hard rules:
- **Renderer is Compatibility (WebGL 2).** No Forward+-only features, no
  compute shaders, no GDExtensions at runtime. Keep draw calls low: merge
  static geometry, reuse cached meshes, avoid real-time lights (use emissive
  colour instead). Check the "visible mesh instances" number printed by the
  tests stays under 450.
- **One material for every solid.** Build meshes with `StyleKit.Builder`:
  `box(transform, size, colour, glow := 0.0, xray := true, tile := 0)`, then
  `flush_to(parent, name, building := false)`. Small dynamic parts use
  `StyleKit.box(size, colour, glow, xray, tile)`, which is cached; recolour with
  `StyleKit.recolor(mesh_instance, size, colour, glow)`. Detail textures come
  from `StyleKit.Tile` (an atlas made by `tools/make_atlas.gd`). Burnt
  versions come from `StyleKit.scorched(mesh)`.
- **Every action needs keyboard and touch controls.** Keyboard actions are
  registered in `scripts/world/controls.gd` (`Controls.KEYS`). Touch buttons
  are drawn in `scripts/ui/touch_controls.gd` (`_buttons()`, `_fire(id)`, and
  labels in `_on_draw`). The left-thumb stick presses the `move_*` actions with
  analogue strength.
- **Style:** flat, bold colours, black outlines, chunky voxels, stylised
  rather than realistic. No gore. Real place names are fine; don't copy
  other games' names, logos, characters or UI wording.
- **Code style:** typed GDScript, small focused scripts, a short `##` doc
  comment at the top of each script explaining what it does and its
  controls.

Key systems already in the code:
- **Level:** `scripts/world/camden_block.gd`, the level root (group `"level"`).
  It builds everything from a seed. It has:
  - `buildings: Array[BuildingData]`, `player`, `camera_rig`, `session`,
    `scanner`, `inside`, `hud`, `touch`
  - the road loop helpers `loop_sample(s)` / `loop_offset(s, side)` /
    `loop_length()`
  - `blackout()`, `trigger_alarm(b)`, `scorch(pos)`
  - Buildings are merged per row in `_build_row()` → `_build_building()`, and
    each building's solid collider is `BuildingData.body`.
- **Buildings:** `scripts/world/building_data.gd` (`BuildingData`) holds use,
  variant, floors, lot transform, doors, windows, and state such as locked,
  shuttered, alarm_armed, cctv_on, powered and overloaded.
- **Cars:** `scripts/traffic/city_car.gd`, an `AnimatableBody3D` that drives
  RoadGenerator AI lanes through a `RoadLaneAgent`.
  - `Kind {CAR, CAB, BUS}`, `Mode {DRIVE, STALLED, RUNAWAY, PLAYER, PARKED, WRECK}`.
  - Player driving is in `_drive_player(delta)`, using `move_and_collide`.
  - Theft goes through `take(player)` / `park()`.
  - Damage goes through a `Damageable` child (`damage`); destruction is
    `on_destroyed()`.
- **Player:** `scripts/player/player.gd` (`CharacterBody3D`).
  - `enter_vehicle(car)` / `exit_vehicle()`; `vehicle` holds the current car.
  - `hack: HackController`, `weapons: WeaponController`, and the `_visual`
    node of body parts.
- **USE key:** `scripts/world/inside_controller.gd` handles C / USE:
  `try_use()`, `use_prompt()`, cars first, then building doors, plus going
  inside and changing floors.
- **Weapons:** `scripts/combat/weapons.gd` (`WeaponController`).
  - Seven weapons, all owned from the start, with instant line-check shots.
  - `fire(at := Vector3.INF)`, `select(name)`, `ammo` dictionary.
- **Damage:** `scripts/combat/damageable.gd` (`Damageable`).
  - `take(amount, kind, from)`; sphere hit areas, or box ones via `box_half`.
  - `immune` list; the static `blast(tree, centre, radius, damage, kind)`.
  - Damage kinds: bullet, melee, taser, explosion, emp, vehicle.
- **Hacking:** `scripts/hacking/hackable.gd` (`Hackable`) gives each device
  two hacks through `hack_actions()` / `on_hack(id)`;
  `scripts/hacking/hack_controller.gd` handles targeting.
- **Session:** `scripts/game/session.gd` (`Session`).
  - Holds money, chaos and heat (0–5 stars) and the scan level.
  - `add_money`, `spend`, `add_heat`, `add_chaos`, `say(text)` for subtitles.
- **Camera:** `scripts/camera/iso_camera_rig.gd` (`IsoCameraRig`), an
  orthographic camera you can rotate. It has `target_zoom`, `shake(amount)`,
  `yaw`, `orbit()` and `zoom_by()`.
- **Effects:** `scripts/fx/fx.gd` (`Fx`), CPU particles only:
  `sparks`, `debris`, `explosion`, `plume`, `water_jet`, `alert_label`.
- **HUD:** `scripts/ui/hud.gd`. Money counter, wanted stars, radar, help box,
  subtitles, and `set_weapon(text)`.

How to check work (run all of these before finishing):
- **Tests:** `godot --headless --path . --script res://tools/tests/run_tests.gd`
  must print "all tests passed" (currently 127 checks).
  - Add new checks with the helpers `_check(ok, message)`, `_go_near(pos)`,
    `_frames(n)` and `_seconds(t)`.
  - Headless runs have a 0×0 window, so drive touch controls by calling
    `world.touch._input(event)` directly.
- **Screenshots:** `godot --path . --resolution 1600x900 --script res://tools/capture_screens.gd`
  saves screenshots to `logs/screens`. Look at them and fix anything that
  looks wrong.
- **Web export:** `godot --headless --path . --export-release "Web" build/web/index.html`
  must succeed.
- **Commit:** one commit per finished section, with a message that lists what
  changed.

---

## 3D — Finish destruction

**Goal:** explosions dent building walls, more street props break, upper
windows shatter, and debris can never pile up enough to slow a phone.

### 3D.1 Wall craters (explosion damage on facades)
1. **Keep the box list for each row.** In `camden_block.gd`, keep the list of
   boxes each row was built from, so a row's merged mesh can be rebuilt. Add a
   small `RowMesh` helper that stores:
   - `Array` of `[transform, size, colour, glow, xray, tile, building_index]`
   - the row's `MeshInstance3D`
   - a `rebuild()` method that re-runs `StyleKit.Builder` over the stored
     boxes and swaps the mesh.
2. **Register buildings as explosion targets.** Add
   `world.damage_facade(centre: Vector3, radius: float)`, and call it from
   `Damageable.blast` callers: car explosions, junction boxes, and later
   grenades. For every building whose footprint is within `radius` of
   `centre`, find its main facade box (the big body box for that
   building_index).
3. **Dent, don't punch through.**
   - Split the part of the facade box near the blast into a grid of 1 m cells
     on the face that faces the blast. Keep the rest of the box as larger
     boxes.
   - Cells inside the blast sphere are pushed in, not removed: replace each
     with a thinner box set back 0.4–0.8 m, coloured darker.
   - Then add a "rubble edge" ring of small boxes in the facade colour.
   - Never open a hole into the hollow building. The player must only see
     inside buildings through the scanner.
4. **Collision:** leave the building's collider as it is (a dent doesn't change
   where you can walk).
5. **Limits:** at most 3 craters per building and 12 per row. After that,
   further explosions there only add scorch marks. Rebuild a row at most
   once per frame; if several explosions hit the same frame, queue them.
6. **Effects:** `Fx.debris` in the facade colour, `camera_rig.shake(0.5)`, and
   a scorch box stuck to the wall.
7. **Tests:**
   - An explosion next to a building increases that row's vertex count.
   - The building's interior is still not visible with the scanner closed.
   - A fourth explosion on the same building doesn't add another crater.
   - The mesh count stays under 450.

### 3D.2 More breakable props
1. **Add props** to the street-prop pass (`_build_street_props`), as separate
   small nodes with `Damageable` children, not merged into `_props`:
   - **Bins:** wheelie bins, green and black. When destroyed, they tip over
     and spill rubbish voxels.
   - **Benches:** break into 3 planks.
   - **Bollards:** when destroyed, they sink into the ground.
   - **Phone boxes** (red, hackable "Ring it"): the glass shatters.
2. **Market stalls:** split each stall into its own node.
   - When destroyed, the canopy collapses (tween its rotation) and goods
     scatter as debris.
   - The card reader on it stops working.
3. **Trees:** after 60 damage, the canopy boxes fall off as debris and the
   trunk stays. Trees are immune to taser, melee and EMP.
4. **Keep the merged mesh lean:** anything breakable must not also be in a
   merged mesh, or the broken one will still show.
5. **Driving into them:** cars driven by the player knock bins, bollards and
   benches over (use `_drive_player`'s collision or a distance check).
6. **Tests:** each prop type breaks from the right damage, and is immune to
   what it should be immune to.

### 3D.3 Upper-floor windows break
1. **Windows as data:** today, upper windows are boxes inside the row mesh
   (lit ones in the `LitWindows` mesh). Record each window's box index in
   `RowMesh` (from 3D.1) so a window can be removed or swapped.
2. **Hit tests:** add a single `Damageable` per building facade with a box
   hit area covering the upper floors (`box_half`). When hit by bullets or
   explosions, find the nearest window to the hit point and break it.
3. **A broken window:** remove the glass box, add a dark "broken" box set
   back 0.1 m, and spawn glass debris. Broken windows stay dark during
   blackouts.
4. **People react:** breaking a window of an occupied building (occupants > 0)
   adds 0.3 heat and makes nearby pedestrians panic.
5. **Tests:**
   - Shooting a window removes it from the lit mesh.
   - A broken window doesn't come back after a blackout ends.

### 3D.4 Debris budget
1. **One debris manager** (`scripts/fx/debris_pool.gd`, group `"debris"`)
   owns every flying chunk. Use one `MultiMeshInstance3D` of a unit cube, with
   per-instance colour, for all debris. Check that the shared toon shader
   picks up instance colour in Compatibility; if not, give the pool its own
   simple unshaded material.
2. **Motion:** simulate in GDScript (gravity, ground bounce at y=0, slide to a
   stop) and fade out after 8 seconds by shrinking scale.
3. **Caps:** 200 chunks on desktop, 90 on phones (`Controls.is_touch_device()`).
   When full, recycle the oldest.
4. **Switch existing effects over:** make `Fx.debris()` and `Fx.explosion()`
   use the pool instead of creating new `CPUParticles3D` nodes. Keep
   `Fx.sparks` as particles.
5. **Tests:**
   - Ten car explosions in a row never exceed the cap.
   - The node count doesn't grow without limit.

### 3D.5 Balance pass
- **Read the numbers first:** tune `WeaponController.WEAPONS`
  (damage, rate, range, ammo, heat).
- **Targets:**
  - Pistol: 3 shots to kill a car is too few; aim for 8–10.
  - Shotgun: 3–4 close-range shots per car.
  - SMG: about 3 seconds of fire per car.
- **Write the final table** into `docs/STAGE3.md`.

---

## 3E — Better car controls

**Goal:** driving feels good with a keyboard and on a phone, each vehicle
type handles differently, crashes hurt your car, and the camera helps you
see where you're going. Police chases in Stage 4 depend on this.

### 3E.1 Vehicle data and handling model
1. **Vehicle stats.** Create `scripts/traffic/vehicle_stats.gd` (a `Resource`,
   or a const dictionary) with one entry per vehicle type: `car`, `cab`, `van`,
   `bus` and `bike` (motorbike). Each entry has:
   - **Speed:** `top_speed`, `reverse_speed`, `accel`, `brake`, `boost`
   - **Turning:** `steer_rate`, `grip` (0–1), `drift_grip`, `mass`
   - **Toughness:** `hp`
   - **Shape:** `length`, `width`
   - **Camera:** `cam_zoom`
2. **Move the handling out of the car.** Replace the fixed numbers in
   `city_car.gd` (`TOP_SPEED`, `REVERSE_SPEED`, the 14/24/6 accelerations, the
   2.2 steering) with these stats. Move player handling into a new script,
   `scripts/traffic/car_handling.gd`, which the car calls from `_drive_player`.
3. **Handling model:** arcade, still kinematic, using `move_and_collide` with
   no `VehicleBody3D` (too heavy for the web build).
   - Track the car's velocity as a `Vector3`, not just a speed.
   - Split velocity into forward and sideways parts each frame. Pull the
     sideways part toward zero by `grip` (or `drift_grip` while drifting), so
     cars slide a little in fast corners.
   - **Steering:** the turning rate scales with speed. It's tighter at low
     speed and gentler at high speed:
     `steer_rate * clamp(speed / 6, 0, 1) * lerp(1.0, 0.55, speed / top_speed)`.
     Turning reverses when reversing.
   - **Engine braking and rolling resistance** when no throttle is pressed.
   - **Collisions:** slide along walls using the collision normal (project the
     velocity onto the wall) instead of bouncing straight back. Head-on hits
     above 10 m/s stop the car and deal damage (see 3E.4).
4. **Body roll and pitch:** tilt the car's mesh (a child node, not the body)
   by up to 6° when cornering and 4° when braking or accelerating, with
   smoothing. This is visual only.
5. **Tests:**
   - Each vehicle type reaches its top speed (within 10%) after holding
     throttle for 6 seconds.
   - A bus turns slower than a car at the same speed.
   - Driving into a wall at an angle slides along it instead of stopping dead.

### 3E.2 Handbrake, drift and boost
1. **New actions:**
   - `handbrake`: Space. Space is currently "hack", so move hack to F only.
   - `boost`: Shift while driving. Shift is sprint on foot.
2. **Handbrake:**
   - Grip drops to `drift_grip` (around 0.15), and the rear swings out: add
     extra turning while handbraking and steering.
   - It slows the car by 30% per second. Releasing it restores grip over 0.3 s.
   - Skid marks: dark thin boxes along the path while sliding, kept in a
     small pool of 60.
3. **Boost:** a 2-second burst of +35% top speed with a 6-second recharge.
   - Shown as a small bar under the money counter while driving.
   - Exhaust flame from `Fx.plume`.
4. **Drift reward:** sustained drifts (over 1.5 s) add chaos points and show
   "DRIFT +x" as a subtitle.
5. **Tests:**
   - Handbrake turns achieve a 90° turn in a smaller radius than normal
     steering.
   - Boost raises top speed and recharges.

### 3E.3 Vehicle types and spawning
1. **Builders for each type** in `city_car.gd`'s `_build_body()`, using
   `StyleKit.Builder` so each is one merged mesh:
   - **Van:** white or colourful box van with side panel decals from atlas
     poster tiles.
   - **Motorbike:** narrow, with rider-less parking and the player sitting on
     it visibly. For bikes, the player model stays visible, leaning into turns.
2. **Traffic mix:** cars 50%, cabs 20%, vans 20%, buses 10%. Some motorbikes are
   parked on the pavement at fixed spots, never in traffic.
3. **What you can steal:** bus no; van, car, cab and bike yes. The use prompt
   names the vehicle type ("Steal van").
4. **Tests:**
   - Every type can be spawned, driven and destroyed.
   - A motorbike shows the rider.

### 3E.4 Damage while driving
1. **Crash damage:**
   - Impacts deal damage to your own car's `Damageable`:
     `damage = max(0, impact_speed - 6) * mass_factor`.
   - Hitting another car damages both.
   - Hitting people is unchanged (they're knocked down).
2. **What shows:**
   - Smoke below 55% health and fire below 25% (already in
     `on_damaged`).
   - Below 40% the car's top speed drops by 30% and it pulls to one side
     slightly.
3. **Loose parts:** each car mesh has two bumpers and four doors as separate
   small boxes, not merged into the body. Heavy hits on that side knock them
   off as debris that stays on the road for 20 s.
4. **On fire:** if the car you're driving catches fire, show the help box
   "Get out! Car on fire." Five seconds later it explodes (existing
   `on_destroyed`), and the player is thrown clear and takes damage once
   player health exists (Stage 4).
5. **Tests:**
   - Repeated wall hits destroy a stolen car.
   - The player is thrown out and survives.
   - Loose parts appear on the road.

### 3E.5 Kerbs and pavements
1. **Off-road cost:** detect when the car is off the road surface. Use the
   distance from the loop centreline via `loop_offset`, compared with
   `ROAD_HALF`.
2. **Mounting a kerb:** a small vertical bump (tween the visual up 0.15 m and
   back), a 15% speed loss, and a light camera shake.
3. **On the pavement:**
   - Top speed is 60%.
   - People get more warning (a bigger panic radius).
   - Lamp posts, bins and bollards (3D.2) block or break.
4. **Tests:** driving onto the pavement lowers top speed; leaving it restores it.

### 3E.6 Driving camera
1. **Look-ahead:** while driving, move the camera's follow point ahead of the
   car along its velocity, by `clamp(speed * 0.6, 0, 14)` m, with exponential
   smoothing (no fixed `lerp` per frame; see the `camera-systems` skill).
2. **Zoom with speed:** from the vehicle's `cam_zoom` to `cam_zoom * 1.35` at top
   speed. Zoom back in when you stop.
3. **Optional auto-rotate** (setting, default off): slowly turn the camera
   toward the direction of travel after 2 s without manual rotation.
   Manual Q/E or drag always wins.
4. **Shake:** crashes shake in proportion to impact speed.
5. **Tests:** at speed, the camera centre is ahead of the car; stopped, it's on
   the car.

### 3E.7 Phone driving controls
1. **Separate layout:** when `player.vehicle` is set, the touch layer switches
   to a driving layout:
   - **Left:** a horizontal steering slider. The thumb's x offset gives the
     steering amount; ignore vertical movement.
   - **Right:** a large GAS pedal (hold), a BRAKE/REVERSE pedal below it, and
     smaller HANDBRAKE and BOOST buttons.
   - **Top right:** OUT (get out), HORN, and FIRE (shoot out of the window,
     3E.8).
2. **Tilt steering** (setting, off by default): use
   `Input.get_accelerometer()`, with roll angle ±25° mapping to full steer.
   Some browsers need permission for motion sensors; if no data arrives,
   fall back to the slider and show a one-time note.
3. **Through the actions:** the pedals press `move_forward` / `move_back`; the
   slider presses `move_left` / `move_right` with analogue strength. Driving
   code must not know which input device is used.
4. **Tests:**
   - Simulated touches on GAS move the car.
   - The slider steers it.
   - The layout switches back on foot.

### 3E.8 Horn, drive-by shooting and radio
1. **Horn:** `horn` action, H, or HORN on touch.
   - Pedestrians within 12 m in front panic and step aside.
   - AI cars ahead within 15 m speed up slightly or change lane if possible
     (`agent.change_lane`).
2. **Drive-by:**
   - While driving, the pistol and SMG can fire out of the side window.
   - Desktop: mouse aim, limited to a 120° arc on either side of the car.
   - Touch: FIRE auto-aims within that arc.
   - Shotguns and grenades are disabled in cars.
   - Heat is as for on-foot shooting.
3. **Radio:**
   - `radio_next` action, R in a car (R is camera reset on foot) or a RADIO
     button on touch, cycles through 4 stations.
   - Show the station name as a subtitle.
   - The actual music comes in Stage 5; for now, just the station names and a
     placeholder, so audio can plug in later. Pick names that fit Camden:
     punk, dub, grime, indie.
4. **Tests:**
   - The horn makes pedestrians in front panic.
   - Drive-by shots only fire inside the side arcs.
   - The radio cycles stations.

### 3E.9 Getting in and out
1. **Getting in:** a 0.4 s animation. The player walks to the driver's door
   (lerp position and rotation), the door opens (rotate the door box), then
   the player hides. Carjacking adds a 0.3 s "pull the driver out" step.
2. **Getting out at speed:** above 8 m/s, the player rolls out: spawn the
   player beside the car, tumble the visual for 0.6 s, and apply small damage
   once health exists. The car keeps rolling and slows with friction (PARKED
   mode with a coasting velocity), and can crash into things.
3. **Never stuck:** if the driver's side is blocked by a wall, exit on the
   other side.
4. **Tests:**
   - Exiting at speed leaves the player on foot, and the car moves on before
     stopping.
   - A blocked door exits through the passenger side.

---

## 3F — A cooler Camden

**Goal:** landmarks and life, so the block feels like Camden at night. Keep
everything inside the web budget.

1. **Rail viaduct and trains:**
   - Extend the existing bridge (`_build_bridge`) into a viaduct crossing the
     whole map: brick arches (atlas BRICK tile), with some arches as lock-up
     shops.
   - A 4-carriage train (merged mesh, coloured livery) crosses every 60–90 s.
     It's kinematic along a straight path, with screen shake and rumble when
     overhead.
   - **Hackable signal box:** "Stop the train on the bridge" holds it for
     20 s; "Wave it through fast" doubles its speed.
2. **Regent's Canal at Camden Lock:**
   - A water strip (a flat box with a simple animated unshaded shader:
     scrolling stripes), towpath paving, and lock gates (2 pairs).
   - **Lock gate hacks:** "Drain the lock" lowers the water level box and
     strands a narrowboat; "Flood the towpath" raises it and makes people
     scatter.
   - **Narrowboats:** 2–3 merged meshes moored, one moving slowly. Each has a
     hackable stereo (a crowd gathers).
3. **Neon and street art:**
   - Add atlas tiles for neon tube signs (pink, cyan, yellow) that flicker in
     the shader with `TIME`. Make sure they're emissive so glow picks them up
     on desktop.
   - Murals on side walls: big fitted tiles. Add 6 new 64×64 mural and graffiti
     tiles to `tools/make_atlas.gd`.
   - Bunting across the market.
4. **Rooftops:**
   - Aerials, water tanks, skylights and a rooftop bar on one building.
   - Hackable satellite dishes: "Intercept" pays intel money; "Broadcast"
     makes every TV on the block show your message (sets a flag that interior
     TVs read).
5. **Day and night:**
   - A 12-minute cycle by default. Sun angle and colour, ambient colour, and
     environment background all lerp through a small gradient table.
   - Windows, lamps and neon get brighter at night.
   - The HUD shows the time on the radar ring.
   - Light rain option (CPU particles, off on phones); puddles as darker
     glinting boxes on the road.
6. **Street life:**
   - **Buskers** (stationary, hackable amp: crowd or feedback).
   - **Delivery drones** fly fixed routes at rooftop height; "Drop the parcel"
     spawns a pickup with random money.
   - **Cyclists** on the road loop edge.
   - **Pigeons:** small particle bursts that scatter when you run past.
7. **Budget:** keep the mesh count under 450 and confirm the frame rate in the
   web build on a phone (show an FPS counter behind a debug key).
8. **Tests:**
   - The train crosses and the signal hack stops it.
   - Lock gates change the water level.
   - Day and night changes lighting values.
   - The drone parcel pays out.

---

## 3G — Voxel art

**Goal:** replace placeholder boxes with real voxel models without breaking
the one-material, low-draw-call setup.

1. **Pipeline:**
   - Models are made in MagicaVoxel and exported as `.vox`, or as OBJ/PLY with
     vertex colours.
   - Write an editor-only import script, `tools/import_vox.gd`, run headless,
     that turns each model into the game's vertex format: colour per vertex,
     outline push direction in UV / UV2.x, and tile in UV2.y.
   - Save the results as `.res` meshes in `art/models/`. No Voxel Tools or
     other GDExtension at runtime.
   - Greedy-mesh the voxels so each model has as few faces as possible.
2. **Player character:**
   - Separate body parts (head, torso, upper and lower arms, legs) as
     separate meshes on the existing pivot structure in `player.gd`, so the
     current code animation keeps working.
   - Add idle, run, aim, hack (phone raised) and knocked-down poses.
3. **Pedestrians:** 6 body variants, with different palettes applied by
   recolouring vertex colours at load.
4. **Vehicles:** car, cab, van, bus and motorbike models replacing
   `_build_body()` boxes. Loose doors and bumpers (3E.4) stay separate parts.
5. **Building kit:**
   - Modules: shopfront, upper floor bay, flat roof, pitched roof, door,
     sash window, shutter.
   - `BuildingData` picks modules by use and style.
   - `_build_building()` stamps them into the row `Builder` instead of plain
     boxes. RowMesh (3D.1) must keep working.
6. **Props:** lamp, bin, bench, hydrant, cash machine, phone box and market
   stall.
7. **Tests:** every model loads and every building still has a door and
   windows. Screenshots before and after for the same seed.

---

## Stage 4 — World and consequences

### 4.1 Player health, getting hurt, respawn
- **Health:** add a `Damageable` to the player (`max_hp` 100) and a health bar
  under the radar. Armour as a second bar.
- **What hurts:** explosions, getting run over, police weapons, car crashes
  (3E.4) and falls.
- **Going down:** at 0 health the player is knocked out. Fade to a short
  "FLATLINED" screen (our own word, not one from another game), and lose 10%
  of your money. Respawn at the nearest safe house: one per district, a
  flat you can enter.
- **Arrest:** if police get within 2 m while you're stunned or stopped for 3 s,
  you're arrested ("NICKED"). Lose your weapons' ammo and 20% of your money,
  and respawn outside the police station.
- **Healing:** snacks from takeaways (buy or steal), and resting at the safe
  house.

### 4.2 Police tied to heat
- **By heat level:**
  - **1–2 stars:** police drones (merged mesh, hover at 8 m, searchlight cone).
    Hackable: "Blind it" or "Send it home".
  - **3 stars:** patrol cars that leave the AI lanes and chase using the 3E
    handling model. Officers on foot with tasers. Roadblocks at loop exits.
  - **4–5 stars:** armed response with pistols, more cars, and a helicopter
    shadow overhead (no helicopter model needed yet).
- **Search:** police have a last-known position. Breaking line of sight for
  15 s (or 25 s at 5 stars) starts the "search": the stars flash grey, and
  heat drains once the search ends without them finding you.
- **Escape tools:**
  - Hide inside a building (3c).
  - Change cars out of sight.
  - Hack CCTV (wipe footage), traffic lights (jam the chasers) and police
    drones.
- **Radar:** police as red and blue blips; a search area as a shaded circle.
- **Tests:**
  - Each heat level spawns the right response.
  - Breaking line of sight leads to escape.
  - Hacking a drone blinds it.

### 4.3 Economy
- **All weapons owned from the start.** Money buys:
  - ammo (in a gun shop in a back room, reached through a contact)
  - armour
  - scanner upgrades (already £150 / £400)
  - new hacks (for example "chain hack": hack 3 targets at once)
  - car resprays (lower heat on a stolen car)
- **Fences:**
  - A garage that buys stolen cars by type and condition.
  - A contact who buys intel (from servers, satellite dishes and phones).
- **Balance:** a quiet night of hacking should earn about the same as one loud
  heist, but the loud heist brings 3+ stars.

### 4.4 More districts
- **Areas:**
  - Camden Lock and the Stables Market
  - Regent's Canal (towpath)
  - Chalk Farm Road and the Roundhouse
  - Camden High Street south to Mornington Crescent
- **Generation:** each district uses the same generator with its own seed,
  shape (not just a loop: add T-junctions and a roundabout with RoadGenerator
  intersections) and building-use weights (more market stalls in the Lock,
  more pubs on the High Street).
- **Streaming:** keep the current district and the neighbour you're heading
  towards loaded, and free the rest. Do the loading in slices across frames
  (as interiors do) to avoid hitches. Show a short loading strip when
  crossing.
- **Phone memory:** stay under 350 MB in Chrome's task manager on desktop as a
  stand-in for phones.

### 4.5 Missions and the phone
- **Phone menu:** Tab, or a PHONE button, opens it, with these apps:
  - Messages (contacts send jobs)
  - Map (a full-screen radar)
  - Upgrades (shop for 4.3)
  - Settings (from 5.3)
  - Scanner shortcut
- **Missions:** data-driven (`res://data/missions/*.json`), with steps such as:
  - go to a place
  - hack a device
  - steal a vehicle type
  - deliver something to a place
  - survive a heat level for N seconds
  - escape
- **Dialogue:** small conversations with Ink or a JSON graph (the
  `dialogue-systems` skill).
- **Content:** 5 starter missions that teach scanning, entering buildings,
  stealing cars, cracking a safe, and escaping the police.

### 4.6 Saving
- **What's saved:** money, scan level, upgrades, ammo, mission progress,
  district, time of day and safe-house position, in the browser's local
  storage (`user://` works in the web build).
- **When:** autosave on entering a safe house and every 2 minutes. One save
  slot plus a "new game" option.
- **Versioning:** include a save version number and migrate old saves.

---

## Stage 5 — Polish and ship

### 5.1 Audio
- **Sound effects:** short compressed `.ogg` files under 30 KB each for:
  - each weapon
  - engine loops by vehicle type (pitch follows speed)
  - tyres skidding, crashes and explosions
  - hack zaps, alarms, sirens and the horn
  - footsteps and the crowd
- **Music:** one loop per district (about 1 MB each) and the 4 radio stations
  (3E.8).
- **Mix:** buses for Music, SFX, UI and Radio. Duck the music under sirens.
  Volume sliders in settings.
- **Browser rule:** start the audio engine on the first tap or click (browsers
  block audio before that). Show "Tap to start" on the title screen.

### 5.2 Game feel
- **Hits:** hit-stop (2–3 frames) on explosions and big crashes.
- **Hacks:** a glitch shader flash on the screen edge.
- **Visual noise:** muzzle flash boxes, shell casings (pooled debris), dust
  puffs when landing, and speed lines when boosting.
- **Tuning:** use the `game-feel` skill.

### 5.3 Menus and settings
- **Title screen:** new game, continue, settings, credits.
- **Settings:**
  - graphics quality (low / medium / high: shadows, glow, render scale)
  - auto-rotate driving camera
  - tilt steering
  - volume sliders
  - key rebinding with conflict checks (the `input-systems` skill)
  - touch button size
- **Pause menu** on Esc, or a pause button on touch.

### 5.4 Performance
- **Profile on a real mid-range Android phone** in Chrome, and on an iPhone in
  Safari.
- **Targets:** 30 fps minimum on phones and 60 on desktop. Under 250 draw calls
  on phones. Load time under 10 s on 4G.
- **Common fixes:** fewer Label3D nodes (bake shop signs into the atlas), merge
  more static props, lower particle counts on phones, and limit active
  pedestrians and cars by distance.
- **Download size:** strip unused add-ons and assets from the export, and serve
  the `.wasm` and `.pck` files compressed (gzip or brotli) from the host.

### 5.5 Publish
- **Upload:** an itch.io HTML5 page via `butler` (the `itch-publish` skill).
  - Viewport 1280×720, fullscreen button, and "mobile friendly" ticked.
  - The SharedArrayBuffer setting off (the build uses no threads).
- **Store page:** screenshots, a short trailer GIF, and controls listed for
  keyboard and touch.
- **Updates:** a changelog in `CHANGELOG.md`. Tag each release in git.
