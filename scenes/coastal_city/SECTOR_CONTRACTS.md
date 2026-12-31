# COASTAL DRIFT METROPOLIS — MASTER SECTOR CONTRACTS & SPECIFICATIONS

## 1. World Specification & Bounding Boxes
- **Total Map Size:** ~2.5km x 1.8km (`X: -1250 to +1250`, `Z: -900 to +900`)
- **World Origin (0,0,0):** Center of Sector C (Central Civic Plaza Roundabout).
- **Sectors:**
  - **Sector A (Sunset Coastal):** `X: 0 to 1250`, `Z: 0 to 900` (Southeast / East Coast)
  - **Sector B (Downtown Grid):** `X: -200 to 450`, `Z: -500 to 100` (Center-East Urban Grid)
  - **Sector C (Central Civic Plaza):** `X: -300 to 300`, `Z: -300 to 300` (Central Roundabout & Park)
  - **Sector D (Mountain Touge):** `X: -1250 to -300`, `Z: -900 to 0` (Northwest Switchbacks)
  - **Sector E (Industrial Docks):** `X: 450 to 1250`, `Z: 0 to 900` (Southeast Port & Containers)
  - **Sector F (Highway & Warehouse):** `X: -600 to 600`, `Z: -900 to -500` (North-East Highway Overpass & Warehouses)

## 2. Road & Junction Connection Points (0.0m Seam Tolerance)
- **Junction A-B (Coastal to Downtown):** `Vector3(350.0, 0.0, 100.0)`, width 15.2m (4-lane avenue), heading North-West.
- **Junction B-C (Downtown to Civic Plaza):** `Vector3(-200.0, 0.0, 0.0)`, width 15.2m, heading West into roundabout.
- **Junction C-D (Civic Plaza to Touge):** `Vector3(-300.0, 0.0, -150.0)`, width 11.4m (3-lane arterial), heading North-West.
- **Junction C-E (Civic Plaza to Docks):** `Vector3(300.0, 0.0, 200.0)`, width 15.2m, heading South-East.
- **Junction B-F (Downtown to Highway):** `Vector3(100.0, 0.0, -500.0)`, width 15.2m, heading North onto elevated bridge.

## 3. Shared Resources & Prefabs
- **Destructible Prop Script:** `res://scripts/DestructibleProp.gd`
- **Player Car:** `res://PlayerCar.tscn` (~4.5m L x 2.0m W x 1.3m H)
- **Road Width Standard:** 3.8m per lane. 4-lane = 15.2m, 2-lane = 7.6m. Sidewalks raised 0.14m with sloped curbs.
