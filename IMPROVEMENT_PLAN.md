# Smash Bandits Ultra - Improvement Plan

## Current State Analysis
The project is a **well-structured, feature-complete mobile arcade racer** with:
- Physics-based drift car controller (raycast suspension, slip-curve tires, 6-speed auto)
- One-thumb circular touch input + WASD fallback
- Procedural city with MultiMesh batching, Recast navmesh, 3 regions
- Persistent garage: 6 cars, 8 paints, 4 finishes, 5 tattoos, 5 stickers, 4 wings, 3 bumpers, 3 exhausts, 5 smoke colors
- Mission system: 8 templates, 3 active slots, 5 Outlaw unlocks
- Police heat state machine (5 stages), coordinated AI with roles
- Custom car paint shader with world-UV projection
- Minimal HUD with score/combo/heat/health, near-miss detection

**Only Police Chase mode is active** (4 other modes exist in data but not implemented).

---

## Priority 1: Activate Missing Game Modes (High Impact)
| Mode | Status | Required Work | Assets Ready |
|------|--------|---------------|--------------|
| **Drift Mode** | Data only | Score system, drift zones, leaderboard, unlock: Cyber Lines tattoo, Tall Drift Wing, Quattro S1 | ✅ Tattoo, Wing, Car |
| **Racing Mode** | Data only | Checkpoints, lap timing, ghost cars, Track Aero Pack unlocks | ❌ Track assets |
| **Car Fight** | Data only | Arena, combat mechanics, health, Armor Spike Pack | ❌ Arena |
| **Car Football** | Data only | Ball physics, goals, match logic, Champion Gold paint | ❌ Stadium |

**Recommendation**: Implement **Drift Mode first** — all unlock assets exist, minimal new content needed.

---

## Priority 2: Visual Polish (High Impact, Low Effort)
- [ ] **Post-processing stack**: Bloom, vignette, color grading, film grain
- [ ] **Screen-space effects**: Motion blur (velocity buffer), SSAO
- [ ] **Better particles**: Tire smoke GPU particles, debris on impact, drift sparks with trails
- [ ] **Weather/Time of Day**: Dynamic sun, rain, night cycle
- [ ] **Screen shake system**: Unified camera shake for impacts, near-misses, explosions

---

## Priority 3: Progression & Retention (Medium Effort)
- [ ] **Daily/Weekly Challenges**: Rotating objectives with bonus rewards
- [ ] **Meta-progression**: Career XP, player level, prestige cosmetics
- [ ] **Leaderboards**: Local best scores per mode, ghost replay system
- [ ] **Replay/Photo Mode**: Save/share best runs

---

## Priority 4: Technical Polish (Medium Effort)
- [ ] **LOD system**: Distance-based mesh swapping for buildings/props
- [ ] **Occlusion culling**: Rooms/portals or software occlusion
- [ ] **Audio spatialization**: 3D audio for engines, sirens, impacts
- [ ] **Settings menu**: Graphics (shadows, particles, post-fx), Controls (sensitivity, layout), Audio
- [ ] **Controller support**: Gamepad mappings, vibration

---

## Priority 5: Quality of Life (Low Effort)
- [ ] **Tutorial/Onboarding**: First-run guided drift lesson
- [ ] **Accessibility**: Colorblind modes, reduced motion, text scaling
- [ ] **Pause menu overhaul**: Resume, Restart, Garage, Settings, Quit
- [ ] **Haptic feedback**: Mobile vibration on impacts, drift entry, near-miss
- [ ] **Crash analytics**: Error reporting, performance metrics

---

## Implementation Order (This Session)
1. **Drift Mode Activation** - New scene, scoring, unlocks
2. **Post-processing Stack** - WorldEnvironment additions
3. **Daily Challenges System** - Autoload with rotating objectives
4. **Settings Menu** - CanvasLayer with graphics/controls/audio tabs
5. **Tutorial Overlay** - First-run guided experience
6. **Controller Support** - InputMap additions, vibration

---

## Files to Create/Modify
| File | Purpose |
|------|---------|
| `scenes/DriftMode.tscn` | New game mode scene |
| `scripts/DriftModeManager.gd` | Drift scoring, zones, leaderboard |
| `autoloads/DailyChallenges.gd` | Rotating daily/weekly objectives |
| `scripts/SettingsMenu.gd` | Graphics/controls/audio settings |
| `scripts/TutorialOverlay.gd` | First-run guided tutorial |
| `shaders/post_process.gdshader` | Bloom, vignette, color grading |
| `world.tscn` | Add post-process WorldEnvironment |
| `project.godot` | InputMap for gamepad, new autoloads |
| `data/CustomizationCatalog.gd` | Activate Drift mode card |
| `autoloads/MissionManager.gd` | Add drift-specific missions |