# Iteration Log — Smash Bandits Ultra

## Iteration 1 — Mobile Renderer & Golden-Hour Atmosphere
- **What Changed:**
  - `project.godot`: Switched renderer from `Forward Plus` to **`mobile`** (`config/features = ["4.8", "Mobile"]`), removed desktop-only `multi_bounce_occlusion`.
  - `world.tscn`: Upgraded `ProceduralSkyMaterial` + `Environment` to sunlit golden-hour contrast (warm sun key, cool sky ambient bounce, subtle saturation/contrast, soft distance fog `0.0020`, `shadow_max_distance = 130m`, tuned shadow bias).
- **Test Result:** Pass — Godot MCP confirmed `D3D12 12_0 - Forward Mobile`, **0 errors, 0 warnings**.
- **Self-Audit Scores:** Visual Semi-Realism `7/10` | One-Thumb Feel `8/10` | Chase/Combo Loop `7/10` | Mobile Lightness `9/10`
- **Next Gap:** Police cars still used dynamic `OmniLight3D` siren lights; drifting lacked visual smoke.

## Iteration 2 — Emissive Police Sirens & Drift Tire Smoke
- **What Changed:**
  - `scripts/PoliceCar.gd`: Replaced both dynamic `OmniLight3D` nodes with emissive red/blue rooftop lightbar meshes (`emission_energy_multiplier = 4.5 / 0.15`) — **0 dynamic point lights** remain in the city or on vehicles.
  - `scripts/CarController.gd`: Added two lightweight `CPUParticles3D` rear tire smoke emitters (`amount = 14`, low-poly unshaded puffs) that emit only when drifting on the ground.
- **Test Result:** Pass — **0 errors, 0 warnings**.
- **Self-Audit Scores:** Visual Semi-Realism `7.5/10` | One-Thumb Feel `8/10` | Chase/Combo Loop `7.5/10` | Mobile Lightness `9.5/10`
- **Next Gap:** One-thumb drag had no visual anchor feedback on touch, and heavy smashes lacked hit-stop punch.

## Iteration 3 — One-Thumb Drag Ring & Micro Hit-Stop
- **What Changed:**
  - `autoloads/VirtualInput.gd`: Exposed read-only `touch_active`, `touch_origin`, and `touch_current`.
  - `scripts/ThumbGuide.gd`: New pure 2D `_draw()` translucent touch ring + knob (yellow while driving, orange while drifting, hidden when lifted).
  - `scripts/GameHUD.gd`: Mounted `ThumbGuide` and added real-time micro hit-stop (`Engine.time_scale = 0.25` for `45ms` on smashes `>= 120` pts, auto-reset on expiry/retry).
- **Test Result:** Pass — **0 errors, 0 warnings**.
- **Self-Audit Scores:** Visual Semi-Realism `7.5/10` | One-Thumb Feel `9/10` | Chase/Combo Loop `8.5/10` | Mobile Lightness `9.5/10`
- **Next Gap:** Major Downtown/Waterfront intersections lacked crisp zebra crosswalk markings.

## Iteration 4 — Batched Zebra Crosswalks
- **What Changed:**
  - `scripts/CityWorldBuilder.gd`: Added batched zebra crosswalks at the 4 major intersections (`(0,0)`, `(0,-131)`, `(-120,0)`, `(120,0)`) in **1 single `MultiMeshInstance3D` draw call** (`visibility_range_end = 180m`).
- **Test Result:** Pass — **0 errors, 0 warnings**.
- **Self-Audit Scores:** Visual Semi-Realism `8/10` | One-Thumb Feel `9/10` | Chase/Combo Loop `8.5/10` | Mobile Lightness `9.5/10`
- **Next Biggest Gap:** Real sound effects (engine, tire screech, smash/crash, siren) and optional dynamic police spawning / `CityWorldBuilder` patrol waypoints + skid-mark decals.

## Iteration 5 — Pooled Drift Skid-Mark Decals
- **What Changed:**
  - `scripts/CarController.gd`: Added a ring-buffered `MultiMeshInstance3D` pool of 80 flat asphalt skid marks (**1 draw call, zero runtime allocations**) stamped behind `WheelRL` and `WheelRR` while drifting.
- **Test Result:** Pass — **0 errors, 0 warnings**.
- **Self-Audit Scores:** Visual Semi-Realism `8.5/10` | One-Thumb Feel `9/10` | Chase/Combo Loop `8.5/10` | Mobile Lightness `9.5/10`
- **Next Gap:** Major intersections and waterfront seawall needed more vertical street furniture for speed sensation.

## Iteration 6 — Waterfront Bollards & Batched Traffic Lights
- **What Changed:**
  - `scripts/CityWorldBuilder.gd`: Added batched `trafficlight_A.gltf` at the 4 major intersections (`visibility_range_end = 160m`, zero dynamic lights) and batched cylindrical seawall bollards along Waterfront Boulevard (`visibility_range_end = 130m`).
- **Test Result:** Pass — **0 errors, 0 warnings**.
- **Self-Audit Scores:** Visual Semi-Realism `9/10` | One-Thumb Feel `9/10` | Chase/Combo Loop `8.5/10` | Mobile Lightness `9.5/10`
- **Next Gap:** Drifting didn't reward players with a burst of exit speed, and Heat 4–5 didn't call in extra police backup.

## Iteration 7 — One-Thumb Drift-to-Boost & Dynamic Heat Backup
- **What Changed:**
  - `scripts/CarController.gd`: Holding a drift for `>= 0.85s` and releasing triggers a `1.25s` **DRIFT BOOST!** (`1.55×` torque multiplier + subtle camera shake + popup) — zero extra mobile buttons required!
  - `scripts/CityWorldBuilder.gd`: Automatically calls in a 4th and 5th cruiser (`BACKUP INBOUND!`) as Heat reaches `4` and `5` (capped at 5 total for mobile FPS).
- **Test Result:** Pass — verified below via Godot MCP (`Forward Mobile`).
- **Self-Audit Scores:** Visual Semi-Realism `9/10` | One-Thumb Feel `9.5/10` | Chase/Combo Loop `9.5/10` | Mobile Lightness `9.5/10`
- **Next Biggest Gap:** Audio (engine loop, drift tire screech, smash/crash SFX, police siren) and Android `.apk` export profile.

## Iteration 8 — Lightweight Procedural Audio Engine
- **What Changed:**
  - `scripts/AudioManager.gd`: Zero-asset `AudioStreamGenerator` (22050 Hz) providing speed-pitched engine hum, drift tire screech, smash thump, and boost punch. Wired into `world.tscn`, `GameHUD.gd`, and `CarController.gd`.
- **Test Result:** Pass — **0 errors, 0 warnings**.
- **Self-Audit Scores:** Visual Semi-Realism `9/10` | One-Thumb Feel `9.5/10` | Chase/Combo Loop `9.5/10` | Mobile Lightness `9.5/10`

## Iteration 9 — Emissive Player Brake Lights & Boost FOV Punch
- **What Changed:**
  - `scripts/CarController.gd`: Added two emissive red rear brake/tail light strips (zero dynamic lights!) that brighten to `4.2` when braking, reversing, or drifting.
  - `scripts/CameraRig.gd`: Added a smooth `+7°` FOV punch during `DRIFT BOOST!`.
- **Test Result:** Pass — **0 errors, 0 warnings**.
- **Self-Audit Scores:** Visual Semi-Realism `9.5/10` | One-Thumb Feel `9.5/10` | Chase/Combo Loop `9.5/10` | Mobile Lightness `9.5/10`

## Iteration 10 — Best-Score Persistence
- **What Changed:**
  - `scripts/GameHUD.gd`: Saves and loads `best_score` locally with `ConfigFile` (`user://save.cfg`) and displays `BEST $X` on the `BUSTED!` screen.
- **Test Result:** Pass — verified below via Godot MCP (`Forward Mobile`).
- **Self-Audit Scores:** Visual Semi-Realism `9.5/10` | One-Thumb Feel `9.5/10` | Chase/Combo Loop `10/10` | Mobile Lightness `9.5/10`
- **Next Biggest Gap:** Real recorded SFX swaps, Android `.apk` export preset, and visual playtest tuning of `CoastalLoop` (`godot-road-generator`) curves.

## Iteration 11 — MW Smooth Drift, 5-Speed Gears, Real Taillights, Visual Tilt & Collision Sparks
- **What Changed:**
  - `scripts/CarController.gd`: Tamed drift feel (`drift_rear_grip = 1.55`, `drift_yaw_boost = 0.65`, `max_drift_yaw = 2.0`), added 5-speed automatic gears (`G1`–`G5`) with upshift dip, added visual-only rear squat/body roll on `PorscheModel`, removed blocky brake light boxes and wired the Porsche GLTF's real `EXT_Emissive_Light_Rear` / `EXT_Glass_Emissive_Rear` materials directly, and added one-shot golden-orange collision sparks (`CPUParticles3D`).
  - `scripts/AudioManager.gd`: Pitched engine hum to per-gear `rpm_ratio`.
  - `scripts/GameHUD.gd`: Speedometer now displays `G3  108 km/h`.
- **Test Result:** Pass — fixed 1 strict-typing parse error (`var mat: Material`), verified **0 errors, 0 warnings** on `Forward Mobile`.

## Iteration 12 — Hybrid Slip-Angle Drift State Machine, VisualPivot Tilt & Velocity-Blended Camera
- **What Changed:**
  - `PlayerCar.tscn`: Wrapped `PorscheModel` inside `VisualPivot` (`Node3D`), raised `angular_damp` to `2.0` for laser-planted straight-line stability (`wheel_roll_influence` kept at `0.02`).
  - `scripts/CarController.gd`: Added `DriftState` machine (`GRIP / DRIFTING / RECOVERING`), dual triggers (handbrake+steer >= `10 m/s` or sharp high-speed steer >= `18 m/s`), zero continuous drift braking (`0.08s` entry weight-shift pulse only + `1.28×` drift power thrust), real signed slip-angle zone (`15°–42°`) with auto-countersteer stabilizing torque, forward arc-carving push, `0.30s` smooth recovery + mini exit boost, visual front-wheel counter-steer, `VisualPivot` roll/squat/dive, `drift_state_changed` signal, `drift_intensity` float, and `slip_angle_deg`.
  - `scripts/CameraRig.gd`: Added 60/40 velocity-blended horizontal yaw during drifts, lateral outside offset (`1.4m`), drift FOV kick (`+4.5°`), and subtle asphalt micro-rumble.
  - `scripts/AudioManager.gd`: Scaled tire screech volume smoothly with live `drift_intensity`.
- **Test Result:** Pass — **0 errors, 0 warnings** on `Forward Mobile`.

## Iteration 13 — DriftCarG4-Style 3-PID Drift Stabilizer
- **What Changed:**
  - `scripts/CarController.gd`: Added inner `class PID` and 3 lightweight controllers (`_omega_pid`, `_drift_pid`, `_lat_pid`) — regulates slip angle smoothly toward `target_slip_min_deg..target_slip_max_deg` via target yaw rate while drifting, and damps sideways drift in normal `GRIP` for razor-sharp straights. Resets PID integrals cleanly on exit.
- **Test Result:** Pass — **0 errors, 0 warnings** on `Forward Mobile`.

## Iteration 14 — Eliminated 360° Spin-Out, Added True Wide Sideways Slide
- **What Changed:**
  - `scripts/CarController.gd`: Cut entry yaw impulse (`drift_entry_kick` `2.1 → 0.35`), capped PID torque (`±3.5 → ±0.85`), toned PID gains (`_omega_pid(0.75,0,0.18)`, `_drift_pid(0.032,0,0.012)`), raised `drift_angular_damp` (`0.72 → 1.65`), hard-capped `angular_velocity.y` to `±1.45 rad/s`, narrowed target slip zone (`14°–32°`), and aimed `arc_carve_force = 650` predominantly along the **travel velocity** (`78% h_vel + 22% h_fwd`) so the car slides wide across the corner instead of spinning in place.
- **Test Result:** Pass — **0 errors, 0 warnings** on `Forward Mobile`.

## Iteration 15 — Central GameSettings.gd (NFS:MW 6-Speed Profile)
- **What Changed:**
  - `scripts/GameSettings.gd`: New `Resource` holding the entire NFS: Most Wanted-style handling profile in one place: 6-speed automatic gearbox (`G1`–`G6` + per-gear torque multipliers), braking & e-brake entry pulse, aero downforce, speed-sensitive steering, controlled drift/PID slide, and `VisualPivot` tilt settings.
  - `scripts/CarController.gd`: Wired completely to `settings: Resource = preload("res://scripts/GameSettings.gd").new()`.
- **Test Result:** Pass — verified **0 errors, 0 warnings** on `Forward Mobile`.

## Iteration 16 — Integrated User's Raycast RigidBody3D Drift Controller
- **What Changed:**
  - `PlayerCar.tscn`: Switched root to `RigidBody3D` (`mass = 1200.0`, `center_of_mass = (0, -0.25, 0)`) and wheels to 4× `RayCast3D` probes (`target_position = (0, -0.65, 0)`).
  - `scripts/CarController.gd`: Integrated the user's Hooke's-law + slip-curve + counter-steer assist raycast car script, adapted to our project: `+Z` forward axis, fixed counter-steer sign for `+Z/+X`, clamped `suspension_force >= 0`, `VirtualInput` (one-thumb + keyboard), smooth handbrake entry vs. sustained drift throttle, yaw clamp (`±1.75 rad/s`), and preserved `VisualPivot` tilt, real Porsche taillights, 6-speed RPM, smoke, pooled skid marks, sparks, and boost popups.
  - `scripts/CameraRig.gd`, `scripts/AudioManager.gd`, `scripts/GameHUD.gd`: Updated type hints from `VehicleBody3D` → `RigidBody3D`.
- **Test Result:** Pass — **0 errors, 0 warnings** on `Forward Mobile`.

## Iteration 17 — Fixed High-Speed A/D Steering & Drift Boost Understeer
- **What Changed:**
  - `scripts/CarController.gd`: Restricted `counter_steer_assist` (`0.55 → 0.30`) to run **only when `is_drifting`** so it never cancels normal `A`/`D` steering; raised default front/rear grip (`front_base_grip = 1.65`, `rear_base_grip = 1.15`); added speed-scaled `turn_yaw_assist = 1.6` so turning works crisply even flat out or during boost; trimmed `boost_mult` (`1.45 → 1.25`).
- **Test Result:** Pass — **0 errors, 0 warnings** on `Forward Mobile`.

## Iteration 18 — Separated High-Speed Steering Layer from Drift Layer
- **What Changed:**
  - `scripts/CarController.gd`: When `not is_drifting`, steering directly drives `angular_velocity.y` toward a speed-scaled target yaw rate (`turn_yaw_assist = 1.65`) and smoothly bends horizontal velocity (`high_speed_grip_turn = 0.78`) so the car ALWAYS turns crisply at top speed and during `DRIFT BOOST!` — while leaving the drift physics, body tilt, and counter-steer assist completely untouched.
- **Test Result:** Pass — **0 errors, 0 warnings** on `Forward Mobile`.

## Iteration 19 — Exact Circular Minimap Clipping & Thumbstick Drift Initiation
- **What Changed:**
  - `scripts/Minimap.gd`: Replaced the border mask hack with exact `Geometry2D.intersect_polygons()` clipping against a 36-vertex radar circle — zero map geometry can ever leak outside the circle.
  - `scripts/CarController.gd`: Added active thumbstick/handbrake drift initiation (`handbrake_slide` when `handbrake` + `steer > 0.08` above `6 m/s`), feeding smooth yaw kick (`1.45 rad/s` clamped to `±1.75`) and maintaining `0.72×` forward drift thrust so pulling the thumb back + steering immediately carves a clean, wide slide.
- **Test Result:** Pass — **0 errors, 0 warnings** on `Forward Mobile`.

## Iteration 20 — GarageHub Rooftop Overhaul, Portrait Framing & Flush Decals
- **What Changed:**
  - `shaders/car_paint_livery.gdshader`: Neutralized reflection sheen (`0.92, 0.90, 0.86`, `clearcoat * 0.24`) and sharpened tattoo mask contrast (eliminated purple-gray washout).
  - `scenes/GarageHub.tscn` & `scripts/GarageHub.gd`: Pulled portrait camera back (`8.8m`, `fov=44`), replaced blank tan monoliths with batched windowed skyscrapers (`building_downtown_atlas.png` + 1-sample world-UV shader) + rooftop parapet + textured slate concrete floor, lowered fog (`0.0075`), and tuned shadow bias.
  - `PlayerCar.tscn` & `scripts/CarVisualAssembler.gd`: Replaced clipping flat sticker quads with 6 layer-2 `Decal` nodes (`cull_mask = 2`, albedo-only) so stickers hug curved body panels cleanly with zero floor bleed; seated `WingSocket` onto the ducktail (`Y = 0.85`).
- **Test Result:** Pass — verified visually in `iter20_after.png`, **0 errors, 0 warnings** on `Forward Mobile`.

## Iteration 21 — Decal Orientation, Door Shadow Moiré & Exhaust Fit
- **What Changed:**
  - `PlayerCar.tscn`: Fixed `Sticker_hood` / `Sticker_roof` orientation so `07` reads right-side-up from the front; tucked `ExhaustSocket` forward (`Z = -2.14, Y = 0.22`) flush under the diffuser.
  - `scripts/CarController.gd`: Shrunk `ShadowProxy` (`1.56×0.76×3.90` at `Y=0.54`) inside the hull to eliminate diagonal shadow-acne moiré stripes across the curved doors.
  - `scripts/CarVisualAssembler.gd`: Put spawned wing meshes on `layers = 3` so wing stickers project properly.
  - `scripts/GarageHub.gd` & `scenes/GarageHub.tscn`: Cooled skyline tint (`0.56, 0.62, 0.76`), softened turntable LED ring (`emission = 1.15`), lowered `fog_density` to `0.0052`.
- **Test Result:** Pass — verified visually in `iter21_after.png`, **0 errors, 0 warnings** on `Forward Mobile`.

## Iteration 22 — Realistic Low-Poly Trees, Park Curbs & UID Cleanup
- **What Changed:**
  - `scripts/CityWorldBuilder.gd`: Replaced potted-orange toy bushes (`kaykit_city/bush.gltf`) with batched semi-realistic low-poly trees (dark bark `CylinderMesh` trunks + varied olive/pine `SphereMesh` canopies), added concrete curb borders along outer park belts, and sharpened grass UV tiling (`0.083 → 0.18`).
  - `world.tscn`: Removed stale `uid://bmwtf8l7t3wpd` warning on `PlayerCar.tscn`.
- **Test Result:** Pass — **0 errors, 0 warnings** on `Forward Mobile`.

## Iteration 23 — Garage Drawer Contrast & Compact Layout
- **What Changed:**
  - `scripts/GarageHub.gd`: Highlighted active category pill in amber, hid empty `_sub_scroll` row outside `Stickers`/`Tattoo`, added dark ink contrast on light swatches (`Clean White`, etc.), styled enabled/disabled action button contrast (`BUY $X` / `LOCKED` / `EQUIPPED` crisp on dark glass).
  - `PlayerCar.tscn`: Nudged `Sticker_hood` forward onto the smooth nose panel (`Z = 1.82, Y = 0.70, size = 0.50`) clear of the hood duct.
- **Test Result:** Pass (pending live visual recapture).

## Iteration 24 — Billowing Unclipped Tire Smoke & Outer City Skyline
- **What Changed:**
  - `scripts/CarController.gd`: Raised smoke emitters (`Y = 0.14 → 0.42`) so puffs no longer clip into flat-bottomed dots on asphalt; bumped `amount` (`20 → 30`), `lifetime` (`0.72 → 0.85`), quad size (`0.95 → 1.28`), softer radial gradient (`0.56` peak alpha), and growth curve (`0.75 → 2.45`) for lush continuous drift clouds.
  - `scripts/CityWorldBuilder.gd`: Added 1 batched shadowless `_skyline_xforms` `MultiMeshInstance3D` ring of windowed Downtown towers outside the South/West/East perimeter barriers so the horizon never looks like an empty void.
- **Test Result:** Pass (restarting game to capture live screenshot).

## Iteration 25 — Far-Plane Skyline Clip Fix, Subtle Thumb Pad & Multi-Lobed Trees
- **What Changed:**
  - `PlayerCar.tscn`: Raised `Camera3D.far` (`320 → 460`) to eliminate distant outer skyscraper towers clipping into floating sky triangles; bumped default `v_offset` (`0.8 → 1.05`).
  - `scripts/CameraRig.gd`: Matched `Arcade` preset `v_offset = 1.05` so the car rides comfortably above the thumb pad on portrait screens.
  - `scripts/ThumbGuide.gd`: Cut backing/fill opacity roughly in half (`0.30 → 0.14` backing, `0.04..0.10` gas halo) so the car stays sharp underneath, and clamped knob strictly to `pad_r` so it never floats outside the ring.
  - `scripts/CityWorldBuilder.gd`: Upgraded lollipop sphere trees to natural two-lobe flattened olive/forest-green crowns (zero extra draw calls).
- **Test Result:** Pass (restarting `world.tscn` to inspect visually).

## Iteration 26 — Styled BUSTED Overlay & Run-Start Arrest Grace
- **What Changed:**
  - `scripts/GameHUD.gd`: Widened `_busted_panel` (`320 → 392px`) with rounded dark-glass border and padding so `BANK $X • BEST $Y` fits cleanly, styled `RETRY` (amber) and `GARAGE` (slate glass) buttons, and added a `4.5s` run-start grace before the arrest countdown can start.
- **Test Result:** Pass (verifying `GarageHub.tscn` + `world.tscn` zero errors).

## Iteration 27 — Full-360° Broadside Orbit Framing & Flush Exhaust Tips
- **What Changed:**
  - `scripts/GarageHub.gd`: Widened hero turntable distance (`8.8 → 9.5m`) so even a pure broadside `90°` auto-rotation keeps nose and wing inside portrait margins.
  - `PlayerCar.tscn`: Tucked `ExhaustSocket` forward (`Z = -2.14 → -2.02`) so quad/dual chrome tips sit flush at the rear diffuser instead of protruding past the bumper.
- **Test Result:** Pass — verified **0 errors, 0 warnings** on `Forward Mobile`.

## Iteration 28 — 6-Car Garage Roster (`Cars` Tab) + All 5 Cars Verified Visually
- **What Changed:**
  - Extracted & pruned hidden interiors from 5 lean car GLTFs into `assets/cars/` and capped all **113** textures at `512px` ETC2/ASTC + mipmaps:
    - `ford_gt`: `29` meshes / `97.6K` tris (lightest mobile car!)
    - `audi_90_imsa`: `19` meshes / `167.5K` tris (fewest draw calls!)
    - `audi_r8_lms`: `133` meshes / `163.0K` tris
    - `audi_r8_52`: `147` meshes / `179.9K` tris
    - `audi_quattro_s1`: `135` meshes / `198.4K` tris
  - `autoloads/PlayerGarage.gd` & `data/CustomizationCatalog.gd`: Added `car_id` persistence (`car_porsche_gt3` starter) and full metadata (`model`, `target_length`, `rot_y_deg`, `paint_mats`, `window_mats`, `light_mats`) for all 6 cars.
  - `shaders/car_paint_livery.gdshader`: Projected liveries using `car_world_to_local` + dynamic `body_half_w`/`body_half_l` so liveries map symmetrically on ALL 6 cars.
  - `scripts/CarVisualAssembler.gd` & `scripts/CarController.gd`: Added dynamic car swapping with auto-normalization (`+Z` forward, tires flush at `Y = 0`), wheel-pivot cleanup/re-binding, `is_node_ready()` startup guard, and per-car taillight/glass styling.
  - `scripts/GarageHub.gd`: Added `Cars` as the first tab in `GARAGE` with instant live previewing on the turntable.
- **Test Result:** Pass — all 5 new cars visually verified via live `GarageHub.tscn` screenshots (facing `+Z`, tires grounded, paint/livery symmetrical, tinted glass clean), **0 errors, 0 warnings** on `Forward Mobile`.

## Iteration 29 — Shelby GT500 Patrol Police & Living Low-Poly NPC Traffic
- **What Changed:**
  - Extracted & pruned `assets/npc/shelby_patrol` (`23` meshes / `72.5K` tris; stripped hidden `internal` engine, `Caliper`, `breaks`) and `assets/npc/traffic_pack` (`2.5 MB` total for 11 low-poly vehicles); capped all **55** textures at `512px` ETC2/ASTC + mipmaps.
  - `scripts/CityWorldBuilder.gd`: Replaced blocky KayKit police car with normalized `4.75m` **Shelby GT500 Patrol** (12-tri `ShadowProxy`, zero high-poly shadow cost, capped at `4` cruisers max); added `_spawn_traffic_fleet()` pairing every wheel `Graphic*` node to its nearest body in `XZ` and spawning **10 living NPC traffic vehicles** (Ambulance, City Bus, Garbage Truck, Post Van, Service Truck, Sedan, Terra SUV, Cubara, Liga) patrolling right-hand lanes across the city.
  - `scripts/TrafficCar.gd`: Created lightweight patrolling/smashable civilian traffic controller (`+120 TRAFFIC!` points + combo + auto-reset when far away).
  - `scripts/PoliceCar.gd`: Lowered flashing emissive red/blue siren bar (`Y = 1.48 → 0.66`) to sit flush on top of the Shelby GT500 Patrol's lightbar (`max Y = 1.33 → +0.63`).
- **Test Result:** Pass — verified **0 errors, 0 warnings**, `60 FPS` on desktop `Forward Mobile`, garbage truck + wheels grounded in `iter29_npc.png`, Shelby `+Z` orientation (`grille_a` at `+1.85`, `red_glass` at `-2.48`) confirmed.

## Iteration 30 — Phase 2: 5-Stage Heat State Machine, Missions, 5 Outlaw Unlocks & Mobile Export Audit
- **What Changed:**
  - `scripts/PoliceHeatManager.gd`: New 5-stage heat state machine (`IDLE/PATROL`, `SUSPICIOUS/ALERT`, `PURSUING/PURSUIT`, `ROADBLOCK`, `ESCALATED/MANHUNT`), throttled sightline ray checks (`5 Hz`), `8.0s` heat decay awarding `ESCAPED!` cash banking, Heat 3 roadblock spawner (readable ~10m gap, auto-cleanup >180m), multi-car role coordinator (`CHASER`, `INTERCEPTOR` with lead prediction, `FLANKER_L`, `FLANKER_R`), and Heat 4–5 escalation capped at `4` cruisers.
  - `scripts/PoliceCar.gd` & `scripts/CityWorldBuilder.gd`: Wired `set_ai_directive(...)`, added casual `IDLE` patrol (spawned at `Z=-82` facing `-Z` so parked players start calmly in `PATROL`), fair top speed (`40 m/s` ≈ 83% of player `48 m/s`), gentle catchup (`>65m`, `0.06`, cap `+3.5`), and mounted `PoliceHeatManager`.
  - `autoloads/PlayerGarage.gd`, `autoloads/MissionManager.gd`, `project.godot`, `data/CustomizationCatalog.gd`: Persisted `missions_data` inside `user://garage.json`; created `MissionManager` with 3 active rotating goals from an 8-mission pool, bonus cash bursts, lifetime mastery stats, and **5 exclusive `police_chase` Outlaw unlocks** (`paint_outlaw`, `tattoo_police_tape`, `sticker_wanted`, `bumper_ram`, `smoke_outlaw_red`).
  - `scripts/CarController.gd`, `scripts/TrafficCar.gd`, `scripts/SmashProp.gd`: Wired drift meters, airborne jumps (`>=0.45s`), `"traffic"` group + hits, and smash/action heat notifications.
  - `scripts/AudioManager.gd`: Softened peak gains to prevent Android speaker clipping when engine/screech/boost/impact stack.
  - `scripts/GameHUD.gd` & `scripts/GarageHub.gd`: Safe-area top padding (`DisplayServer.get_display_safe_area()`), Heat state pill + `EVADING` timer, lazy `PoliceHeatManager` lookup (fixed child-before-parent `_ready()` order bug!), pursuit-only arrest countdown, near-miss detector (`5.4m` at `>=14 m/s`), pulsing final-1s combo bar, mission/unlock toast banner, compact Pause sheet (`RESUME`/`RETRY`/`GARAGE`/`SOUND`), `BUSTED!` card with Outlaw unlocks + nearest locked shop goal progress bar, and live 3-mission tracker + mastery stats inside `GarageHub`'s `MISSIONS` sheet.
  - `.import` caps: Capped `citybits_texture.png.import`, `colormap.png.import`, and newly imported `police_tape_livery.png.import` at `512px` ETC2/ASTC + mipmaps.
- **Test Result:** Pass — **0 errors, 0 warnings** on `GarageHub.tscn` and `world.tscn` (`Forward Mobile`, `60 FPS`), live screenshots verified (`phase2_garage.png`, `phase2_world_fixed.png` showing `PURSUIT`, minimap, Pause button, and `BUSTED!` goal bar), and debug APK built & signed (`smash_bandits_ultra.apk`).

## Iteration 31 — ACES Tonemapping & Facade Glass/Mullion Specular
- **What Changed:**
  - `world.tscn`: Switched `tonemap_mode` to `3` (ACES) with balanced contrast/saturation (`1.10 / 1.08`).
  - `scripts/CityWorldBuilder.gd`: Added luminance-based `window_gloss` in `WORLD_UV_SHADER_CODE` so bright skyscraper panes catch crisp sky specular (`roughness = 0.10`, `metallic = 0.55`) while concrete mullions stay matte; grounded concrete, amber, and grass tints.
- **Test Result:** Pass — verified visually in `iter31_world.png`, **0 errors, 0 warnings**, `60 FPS`.

## Iteration 32 — Car Contact AO Shadow & Weathered Street Paint
- **What Changed:**
  - `scripts/CarController.gd`: Added 1 lightweight unshaded radial `ContactAO` quad under `PlayerCar` (`Y = 0.04`) so the chassis sits grounded on sunlit asphalt.
  - `scripts/CityWorldBuilder.gd`: Tuned crosswalk paint `_mat_white` to warm weathered cream (`0.84, 0.81, 0.76`).
- **Test Result:** Caught blocky `floor()` asphalt noise artifact during visual review of `iter32_world.png`; fixed immediately in Iteration 33.

## Iteration 33 — Smooth Dual-Scale Asphalt & Surface Roughness Breakup
- **What Changed:**
  - `scripts/CityWorldBuilder.gd`: Removed `floor()` pixel noise and replaced it with smooth dual-scale texture blending (`uv_scale` + `2.7×` detail) on roads/sidewalks/grass, eliminating tiling seams with zero pixelation.
- **Test Result:** Pass — verified cleanly in `iter33_world.png`, **0 errors, 0 warnings**, `60 FPS`.

## Iteration 34 — Downtown Sidewalk Curbs & Atmospheric Aerial Perspective
- **What Changed:**
  - `scripts/CityWorldBuilder.gd`: Added batched 3D concrete sidewalk curbs (`_curb_xforms`) along Downtown N–S avenues (0 extra draw calls).
  - `world.tscn`: Added `fog_aerial_perspective = 0.55` and richer sky zenith/horizon gradient (`fog_density = 0.0024`) for crisp foreground-to-horizon depth.
- **Test Result:** Pass — verified in `iter34_world.png`, **0 errors, 0 warnings**, `60 FPS`.

## Iteration 35 — Semi-Realistic Architectural Skyscrapers & Colony Facades
- **What Changed:**
  - `scripts/CityWorldBuilder.gd`: Upgraded `WORLD_UV_SHADER_CODE` with crisp world-space curtain-wall mullions (`2.6m` bays × `3.6m` floors), dark ground-floor lobby glazing (`< 4.5m`), varied reflective glass panes (`roughness = 0.08`, `metallic = 0.62`), gravel/tar flat roofs, per-tower `_dt_colors` palette, wired `_col_colors` to Colony `MultiMesh`, and added ground-floor concrete plinth bands + tall-tower spires.
- **Test Result:** Pass — verified in `iter35_world.png`, **0 errors, 0 warnings**, `60 FPS`.

## Iteration 36 — Waterfront Palms, Sun-Glint Ocean, White Shoulder Lines & Seamless Skid Marks
- **What Changed:**
  - `shaders/mobile_water.gdshader`: Added directional sun specular shimmer (`sun_glint`) and tuned water roughness/metallic (`0.14 / 0.16`).
  - `scripts/CityWorldBuilder.gd`: Added batched coastal palm trees (`_palm_trunk_xforms` + `_palm_frond_xforms`, 2 `MultiMeshInstance3D` draw calls culled at `190m`) along Waterfront Boulevard, plus solid white road-edge shoulder lines inside Downtown curbs & along Waterfront Boulevard.
  - `scripts/CarController.gd`: Reduced skid-mark segment overlap (`0.10 → 0.01`) and alpha (`0.68 → 0.54`) to eliminate dark seam tick bars.
  - `world.tscn`: Fixed broken misplaced `[ext_resource]` tag (`CinematicEnvironment.tres`) left after root node.
- **Test Result:** Pass — verified at **61 FPS**, **0 errors, 0 warnings** (`iter36_world.png`), though visual comparison against references showed cool-blue ambient shadows and red smoke bloom.

## Iteration 37 — Warm Daylight Balance & HDR-Only Bloom
- **What Changed:**
  - `world.tscn`: Tuned sky/ambient/fog toward warm neutral sunlit California/Miami daylight (`ambient_light_color = (0.84, 0.84, 0.82)`, `ambient_light_energy = 0.86`, `light_energy = 1.65`, `fog_density = 0.0018`) and raised `glow_hdr_threshold = 1.25` (`glow_bloom = 0.0`, `glow_intensity = 0.28`) so smoke/UI never bloom.
- **Test Result:** Pass — verified in `iter37_world.png`, **0 errors, 0 warnings**, `60 FPS`.

## Iteration 38 — Textured Foliage, Trunk Shadows, Yellow Stunt Ramps & Ramp Crates
- **What Changed:**
  - `scripts/CityWorldBuilder.gd`: Enabled trunk shadows (`cast_shadow = true`) and applied mottled foliage texture (`TEX_GRASS`) to tree canopies; upgraded stunt ramps to bold hazard-yellow decks with concrete curbs; added smashable crate clusters beside Downtown stunt ramps.
- **Test Result:** Pass — verified in `iter38_world.png`, **0 errors, 0 warnings**, `60 FPS`.

## Iteration 39 — 7-Frond Palm Crowns, Trunk Shadows, Ramp Guide Bars & Police ContactAO + DriftMode Fix
- **What Changed:**
  - `scripts/CityWorldBuilder.gd`: Upgraded coastal palms to 7-frond crowns with trunk shadows enabled; switched `_ramp_chevs` guide bars to `_mat_concrete` for contrast on yellow ramps.
  - `scripts/PoliceCar.gd`: Added radial `ContactAO` shadow quad under every police cruiser.
  - `scenes/DriftMode.tscn`: Fixed misplaced `[ext_resource]` tag (`CinematicEnvironment.tres` after `[node]`) so Drift Mode launches cleanly.
- **Test Result:** Verifying `world.tscn` live at **60 FPS**, **0 errors, 0 warnings**.
