# Python bridge (Steps 3 & 4)

Turns the game's UDP stream into BLE FTMS commands for a **Magene T110** smart
trainer.

```
Godot --UDP 127.0.0.1:5005--> bridge.py --BLE FTMS 0x11--> T110
```

## Install

```bash
cd bridge
python -m venv .venv
.venv\Scripts\activate            # Windows
pip install -r requirements.txt
```

## Run

```bash
# No hardware needed - just prints the stream coming from the game:
python bridge.py --dry-run

# Real trainer (looks for a BLE device whose name contains "T110"):
python bridge.py
```

Options: `--name T110`, `--port 5005`, `--scan-timeout 6`.

## UDP packet (must match `godot/scripts/game.gd`)

Little-endian, 12 bytes, no padding (`struct '<ffI'`):

| offset | type    | field             |
|--------|---------|-------------------|
| 0      | float32 | gradient_percent  |
| 4      | float32 | speed_kmh         |
| 8      | uint32  | surface_id (0/1/2)|

## FTMS command

`Set Indoor Bike Simulation Parameters` (Op Code `0x11`) written to the Fitness
Machine Control Point `0x2AD9` after requesting control:

```
[0x11][wind u16][grade i16][crr u8][cw u8]
```

- grade is clamped to **+/- 6 %** (the T110's limit)
- written at most **10 Hz** (the game already throttles to 5 Hz)
- GATT writes follow the characteristic properties. A matching FTMS success
  indication confirms the command. Missing acknowledgements are shown as
  unconfirmed in the ride HUD.
- One second without road data resets the requested grade to zero.

The script auto-reconnects: it keeps scanning until it finds the trainer, and
reconnects if the BLE link drops.
