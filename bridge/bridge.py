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
the Fitness Machine Control Point (0x2AD9). FTMS results are relayed to Godot.
"""

from __future__ import annotations

import argparse
import asyncio
import json
import math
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
FTMS_SERVICE = "00001826-0000-1000-8000-00805f9b34fb"
FTMS_CONTROL_POINT = "00002ad9-0000-1000-8000-00805f9b34fb"
INDOOR_BIKE_DATA = "00002ad2-0000-1000-8000-00805f9b34fb"
OP_REQUEST_CONTROL = 0x00
OP_SET_SIM_PARAMS = 0x11

# FTMS "Set Indoor Bike Simulation Parameters" payload fields
WIND_SPEED = 0        # uint16, 0.001 m/s units
CRR = 40              # uint8, 0.0001 units  -> 0.004 rolling resistance
CW = 51               # uint8, 0.01 units    -> 0.51 kg/m wind resistance

MAX_GRADE_PCT = 6.0   # Magene T110 physical limit
MIN_SEND_INTERVAL = 0.1   # never write faster than 10 Hz

DEFAULT_NAME = "T110"
PREFERRED_NAME = "12268-5"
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
        self.control = "requesting"
        self.sent_grade = 0.0
        self.last_road = float("-inf")
        self.last_sent = 0.0
        self.status = "searching"
        self.last_poll = time.monotonic()
        self.stop_requested = False
        self.session = ""
        self.sample_time = -10.0
        self.rpm = None
        self.cadence_time = -10.0
        self.kmh = None

    def on_bike_data(self, sender, data):
        if len(data) < 4:
            return
        flags = struct.unpack_from("<H", data)[0]
        offset = 2
        now = time.monotonic()
        if not flags & 1:
            speed = struct.unpack_from("<H", data, offset)[0]
            if speed != 0xffff:
                self.kmh = speed / 100
                self.sample_time = now
            offset += 2
        if flags & 2:  # average speed
            offset += 2
        if flags & 4 and len(data) >= offset + 2:
            raw = struct.unpack_from("<H", data, offset)[0]
            if raw != 0xffff:
                self.rpm = raw / 2
                self.cadence_time = now

    def snapshot(self):
        fresh = time.monotonic() - self.sample_time < 3
        return json.dumps(dict(status=self.status, control=self.control, grade=self.sent_grade,
                               rpm=self.rpm if time.monotonic() - self.cadence_time < 3 else None,
                               kmh=self.kmh if fresh else None)).encode()

    def update(self, grade: float, speed: float, surface: int) -> None:
        if not math.isfinite(grade):
            return
        self.last_road = time.monotonic()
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
        if self.state.session and data == b"STOP" + self.state.session.encode():
            self.state.stop_requested = True
        elif data == b"T110?" + self.state.session.encode():
            self.state.last_poll = time.monotonic()
            self.transport.sendto(self.state.snapshot(), addr)
        elif len(data) == 12:
            grade, speed, surface = struct.unpack_from("<ffI", data, 0)
            self.state.update(grade, speed, surface)


def select_device(discovered, name: str):
    fallback = None
    for device, adv in discovered.values():
        names = [(n or "").strip().casefold() for n in (device.name, adv.local_name)]
        if name == DEFAULT_NAME and PREFERRED_NAME in names:
            return device
        if fallback is None and any(name.casefold() in n for n in names):
            fallback = device
    return fallback


async def find_device(name: str, timeout: float):
    bleak = _import_bleak()
    print(f"Scanning for '{name}' for {timeout:.0f}s ...", flush=True)
    async with bleak.BleakScanner() as scanner:
        if name == DEFAULT_NAME:
            async def preferred():
                async for device, adv in scanner.advertisement_data():
                    if PREFERRED_NAME in (device.name, adv.local_name):
                        return device
            try:
                return await asyncio.wait_for(preferred(), timeout)
            except asyncio.TimeoutError:
                pass
        else:
            await asyncio.sleep(timeout)
        return select_device(scanner.discovered_devices_and_advertisement_data, name)


class ControlPoint:
    """Serialize FTMS procedures and match indications to the requested opcode."""

    def __init__(self, client):
        self.client = client
        self.char = client.services.get_characteristic(FTMS_CONTROL_POINT)
        self.responses = asyncio.Queue()
        self.indications = False
        self.timed_out = set()

    def on_response(self, sender, data):
        if len(data) >= 3 and data[0] == 0x80:
            self.responses.put_nowait((data[1], data[2]))

    async def subscribe(self):
        if self.char is None:
            raise RuntimeError("FTMS control point missing")
        if "indicate" in self.char.properties or "notify" in self.char.properties:
            await self.client.start_notify(self.char, self.on_response)
            self.indications = True

    async def command(self, packet):
        while not self.responses.empty():
            self.responses.get_nowait()
        # GATT write acknowledgement and FTMS procedure result are distinct.
        await asyncio.wait_for(self.client.write_gatt_char(
            self.char, packet, response="write" in self.char.properties), 2)
        if not self.indications:
            return None
        deadline = time.monotonic() + 1.0
        while True:
            try:
                op, result = await asyncio.wait_for(
                    self.responses.get(), deadline - time.monotonic())
            except asyncio.TimeoutError:
                # A late result has no sequence number. Do not attribute it to
                # a newer grade on this connection.
                self.timed_out.add(packet[0])
                return None
            if op == packet[0]:
                return None if result == 1 and op in self.timed_out else result


async def send_loop(client, state: BikeState) -> None:
    cp = ControlPoint(client)
    await cp.subscribe()
    controlled = False
    last_packet = None
    try:
        while client.is_connected:
            if not controlled:
                state.control = "requesting"
                result = await cp.command(bytes([OP_REQUEST_CONTROL]))
                if result not in (1, None):
                    state.control = "denied"
                    await asyncio.sleep(2)
                    continue
                controlled = True
                last_packet = None

            now = time.monotonic()
            # Menu, pause, or a stalled game must not leave the last hill active.
            grade = state.grade if now - state.last_road < 1.0 else 0.0
            packet = build_sim_packet(grade)
            if packet != last_packet or now - state.last_sent >= 2.0:
                result = await cp.command(packet)
                if result == 5:  # control lost
                    controlled = False
                    state.control = "denied"
                    await asyncio.sleep(1)
                    continue
                if result not in (1, None):
                    state.control = "rejected"
                    await asyncio.sleep(2)
                    continue
                state.control = "confirmed" if result == 1 else "unconfirmed"
                state.sent_grade = struct.unpack_from("<h", packet, 3)[0] / 100
                last_packet = packet
                state.last_sent = time.monotonic()
            await asyncio.sleep(MIN_SEND_INTERVAL)
    finally:
        if controlled and client.is_connected:
            try:
                await cp.command(build_sim_packet(0))
            except Exception:
                pass


async def trainer_task(state: BikeState, name: str, scan_timeout: float) -> None:
    cached = True
    while True:
        try:
            state.status = "searching"
            device = await find_device(name, scan_timeout)
            if device is None:
                state.status = "missing"
                print("Trainer not found. Retrying in 5 s ...", flush=True)
                await asyncio.sleep(5.0)
                continue

            state.status = "connecting"
            print(f"Connecting to {device.name} [{device.address}] ...", flush=True)
            bleak = _import_bleak()
            async with bleak.BleakClient(device, timeout=10, services=[FTMS_SERVICE],
                                         winrt={"use_cached_services": cached}) as client:
                state.status = "subscribing"
                try:
                    await asyncio.wait_for(client.start_notify(
                        INDOOR_BIKE_DATA, state.on_bike_data), 12)
                except Exception as exc:
                    if not client.is_connected or "unreachable" in str(exc).lower():
                        state.status = "link_lost"
                    elif isinstance(exc, asyncio.TimeoutError):
                        state.status = "notify_timeout"
                    else:
                        state.status = "notify_failed"
                    raise
                state.status = "connected"
                try:
                    await send_loop(client, state)
                except Exception as exc:
                    print(f"FTMS control failed: {exc!r}", flush=True)
                    state.control = "unavailable"
                    await asyncio.sleep(3)
        except Exception as exc:
            if state.status == "connecting":
                state.status = "link_failed"
            elif state.status not in ("link_lost", "notify_timeout", "notify_failed"):
                state.status = "error"
            cached = not cached
            print(f"connection error: {exc!r}", flush=True)

        finally:
            state.control = 'requesting'
            state.kmh = None
            state.rpm = None
            if state.status == "connected":
                state.status = "reconnecting"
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
    p.add_argument("--game", default="", help="exit when game stops polling")
    p.add_argument("--name", default=DEFAULT_NAME, help="BLE trainer name to look for")
    p.add_argument("--port", type=int, default=DEFAULT_PORT, help="UDP port to listen on")
    p.add_argument("--scan-timeout", type=float, default=6.0, help="BLE scan duration (s)")
    p.add_argument("--dry-run", action="store_true",
                   help="do not use BLE, just print the UDP stream")
    return p.parse_args()


async def main() -> None:
    args = parse_args()
    state = BikeState()
    state.session = args.game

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
            task = asyncio.create_task(trainer_task(state, args.name, args.scan_timeout))
            if args.game:
                while not task.done():
                    await asyncio.sleep(0.1)
                    if state.stop_requested or time.monotonic() - state.last_poll > 15:
                        task.cancel()
                        await asyncio.gather(task, return_exceptions=True)
                        return
            await task
    finally:
        transport.close()


if __name__ == "__main__":
    try:
        asyncio.run(main())
    except KeyboardInterrupt:
        print("\nStopped.")
