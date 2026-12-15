# graveloop.

![Indoor cycling game](https://img.shields.io/badge/indoor_cycling-game-487FFF?style=flat-square)

Ride a real bike through a virtual island. The hills on screen change the resistance on your smart trainer.

![Graveloop world](_world0.png)

Graveloop is a personal project built with Godot. Explore gravel roads, ride along the coast, or try a few jumps. You can also play without a trainer.

## Getting started

On Windows, turn on Bluetooth and wake up your Magene T110. Close any other apps connected to the trainer.

- Open the game, connect the T110 and start riding.
- Use a keyboard, Xbox controller or an ESP32 handlebar controller.
- Keep `bridge.exe` next to the exported game. It starts automatically.

## Running from source

Requires Godot 4.x and Python 3.10+.

```powershell
cd bridge
pip install -r requirements.txt
python bridge.py
```

Open `godot/project.godot` in Godot and press F5. Use `python bridge.py --dry-run` to test without hardware.

## Controls

| Action | Keyboard | Xbox |
| --- | --- | --- |
| Steer | A / D | Right stick |
| Accelerate / brake (without trainer) | ↑ / ↓ | Left stick |
| Lean | W / S | Left stick |
| Jump | Space | X |
| Camera | C | Y |
| Pause | Esc | Menu |

## The project

- [Game](godot/) — Godot, terrain, bike physics and routes.
- [Trainer bridge](bridge/) — Python, Bluetooth FTMS and resistance control.
- [Handlebar controller](esp32_gamepad/) — ESP32-S3 and MPU6050.

Currently tested with the Magene T110. Still a work in progress.

![Graveloop ride](_ride0.png)
