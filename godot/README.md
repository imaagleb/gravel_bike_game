# Godot game (Step 2)

Indoor-cycling game: you ride a procedural forest road; hills define the
gradient the trainer resists, and the surface type changes your speed. Input
comes from either the ESP32 handlebar controller (a BLE gamepad) or the keyboard.

## Open / run

1. Open **`godot/project.godot`** in Godot 4.x.
2. Press **Play (F5)** — the main scene is `scenes/main.tscn`.

Everything (world, terrain, bike, camera, HUD) is built in code, so the
`.tscn` file is trivial and there is nothing to wire by hand.

## Controls

| Action      | Gamepad                 | Keyboard |
|-------------|-------------------------|----------|
| Steer left  | Handlebar tilt left     | `A`      |
| Steer right | Handlebar tilt right    | `D`      |
| Jump        | BOOT button             | `Space`  |

> The input actions `steer_left` / `steer_right` / `jump` are created at runtime
> in `scripts/game.gd` and bound to **Joypad Axis 0** and **Joypad Button 0**.
> If your board reports different indices, edit `_setup_input_map()`.

## What it does

- `scripts/terrain.gd` — 3000 m road with rolling hills (the gradient the trainer
  feels) plus alternating asphalt / gravel / grass sections, and a roadside forest
  with 27 tree species (summer foliage from the gravel-rally pack), a dense grass
  field, plus rocks, mushrooms and fallen logs.
- `scripts/bike.gd` — the player (CharacterBody3D): auto-rolls forward, steers
  sideways, hops on jump.
- `scripts/game.gd` — world/light/fog, chase camera, a power model (hills slow
  you down) and a 5 Hz UDP stream of `grade / speed / surface` to
  `127.0.0.1:5005` for the Python bridge.

## Files

```
project.godot
scenes/main.tscn        # minimal root node; the rest is spawned in code
scripts/game.gd         # world, input, camera, power model, UDP sender, HUD
scripts/terrain.gd      # procedural road + hills + trees + trimesh collision
scripts/bike.gd         # player bike (CharacterBody3D)
scripts/hud.gd          # on-screen speed / grade / surface readout
```
