#!/usr/bin/env python3
"""
cycle_app :: Python bridge  (Steps 3 & 4)

Bridges the Godot game and a Magene T110 smart trainer.

  Godot  --UDP 127.0.0.1:5005-->  this script  --BLE FTMS-->  T110

The game streams a small packet every 0.2 s:

    offset  type      field
    0       float32   gradient_percent
    4       float32   speed_kmh
    8       uint32    surface_id (0=asphalt 1=gravel 2=grass)

little-endian, no padding (struct '<ffI').

The gradient (clamped to the T110's +/- 6 %) is turned into an FTMS
"Set Indoor Bike Simulation Parameters" command (Op Code 0x11) and written to
the Fitness Machine Control Point (0x2AD9) with response=False - the T110 often
does not acknowledge FTMS writes, so waiting for a reply would just time out.
"""

from __future__ import annotations

import argparse
import asyncio
import struct
import sys
import time


def _import_bleak():
    """Import bleak lazily so --dry-run and the self-test work without it."""
    try:
        import bleak
        return bleak
    except ImportError:
        print("bleak is not installed. Run:  pip install -r requirements.txt", file=sys.stderr)
        raise SystemExit(1)

# --- BLE / FTMS constants ---------------------------------------------------
FTMS_CONTROL_POINT = "00002ad9-0000-1000-8000-00805f9b34fb"
OP_REQUEST_CONTROL = 0x00
OP_SET_SIM_PARAMS = 0x11

# FTMS "Set Indoor Bike Simulation Parameters" payload fields
WIND_SPEED = 0        # uint16, 0.001 m/s units
CRR = 40              # uint8, 0.0001 units  -> 0.004 rolling resistance
CW = 51               # uint8, 0.01 units    -> 0.51 kg/m wind resistance

MAX_GRADE_PCT = 6.0   # Magene T110 physical limit
MIN_SEND_INTERVAL = 0.1   # never write faster than 10 Hz

DEFAULT_NAME = "T110"
DEFAULT_PORT = 5005


def build_sim_packet(grade_pct: float) -> bytes:
    """Build an FTMS 0x11 Set Indoor Bike Simulation Parameters command."""
    grade = max(-MAX_GRADE_PCT, min(MAX_GRADE_PCT, grade_pct))
    grade_units = int(round(grade * 100.0))          # 0.01 % units, signed
    return struct.pack("<B H h B B", OP_SET_SIM_PARAMS, WIND_SPEED, grade_units, CRR, CW)


class BikeState:
    """Latest values received from the game."""

    def __init__(self) -> None:
        self.grade = 0.0
        self.speed = 0.0
        self.surface = 0
        self.dirty = True
        self.last_sent = 0.0

    def update(self, grade: float, speed: float, surface: int) -> None:
        if abs(grade - self.grade) > 0.01 or surface != self.surface:
            self.dirty = True
        self.grade = grade
        self.speed = speed
        self.surface = surface


class _UDPProtocol(asyncio.DatagramProtocol):
    def __init__(self, state: BikeState) -> None:
        self.state = state
        self.transport = None

    def connection_made(self, transport) -> None:
        self.transport = transport

    def datagram_received(self, data: bytes, addr) -> None:
        if len(data) >= 12:
            grade, speed, surface = struct.unpack_from("<ffI", data, 0)
            self.state.update(grade, speed, surface)


async def find_device(name: str, timeout: float):
    bleak = _import_bleak()
    print(f"Scanning for '{name}' for {timeout:.0f}s ...", flush=True)
    discovered = await bleak.BleakScanner.discover(timeout=timeout, return_adv=True)
    for device, _adv in discovered.values():
        if device.name and name.lower() in device.name.lower():
            return device
    return None


async def send_loop(client: BleakClient, state: BikeState) -> None:
    while client.is_connected:
        now = time.monotonic()
        if state.dirty and (now - state.last_sent) >= MIN_SEND_INTERVAL:
            packet = build_sim_packet(state.grade)
            try:
                await client.write_gatt_char(FTMS_CONTROL_POINT, packet, response=False)
            except Exception as exc:
                print(f"write failed: {exc!r}", flush=True)
                return
            state.last_sent = time.monotonic()
            state.dirty = False
            print(f"grade {state.grade:+5.1f}%  speed {state.speed:4.1f} km/h  "
                  f"surface {state.surface}  ->  {packet.hex(' ')}", flush=True)
        await asyncio.sleep(0.02)


async def trainer_task(state: BikeState, name: str, scan_timeout: float) -> None:
    while True:
        try:
            device = await find_device(name, scan_timeout)
            if device is None:
                print("Trainer not found. Retrying in 5 s ...", flush=True)
                await asyncio.sleep(5.0)
                continue

            print(f"Connecting to {device.name} [{device.address}] ...", flush=True)
            bleak = _import_bleak()
            async with bleak.BleakClient(device) as client:
                print("Connected. Streaming simulation parameters.", flush=True)
                try:  # best effort; the T110 may ignore this
                    await client.write_gatt_char(FTMS_CONTROL_POINT,
                                                bytes([OP_REQUEST_CONTROL]),
                                                response=False)
                except Exception as exc:
                    print(f"(request control skipped: {exc!r})", flush=True)
                await send_loop(client, state)
        except Exception as exc:
            print(f"connection error: {exc!r}", flush=True)

        print("Reconnecting in 3 s ...", flush=True)
        await asyncio.sleep(3.0)


async def dry_run(state: BikeState) -> None:
    """Print the incoming stream without touching any BLE hardware."""
    while True:
        print(f"[dry-run] grade {state.grade:+5.1f}%  speed {state.speed:4.1f} km/h  "
              f"surface {state.surface}", flush=True)
        await asyncio.sleep(0.5)


def parse_args() -> argparse.Namespace:
    p = argparse.ArgumentParser(description="cycle_app UDP -> BLE FTMS bridge")
    p.add_argument("--name", default=DEFAULT_NAME, help="BLE trainer name to look for")
    p.add_argument("--port", type=int, default=DEFAULT_PORT, help="UDP port to listen on")
    p.add_argument("--scan-timeout", type=float, default=6.0, help="BLE scan duration (s)")
    p.add_argument("--dry-run", action="store_true",
                   help="do not use BLE, just print the UDP stream")
    return p.parse_args()


async def main() -> None:
    args = parse_args()
    state = BikeState()

    loop = asyncio.get_running_loop()
    transport, _protocol = await loop.create_datagram_endpoint(
        lambda: _UDPProtocol(state),
        local_addr=("127.0.0.1", args.port),
    )
    print(f"Listening on udp://127.0.0.1:{args.port}", flush=True)

    try:
        if args.dry_run:
            await dry_run(state)
        else:
            await trainer_task(state, args.name, args.scan_timeout)
    finally:
        transport.close()


if __name__ == "__main__":
    try:
        asyncio.run(main())
    except KeyboardInterrupt:
        print("\nStopped.")
