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


class CrankSensor:
    def __init__(self, wheel_on_crank=False):
        self.wheel_on_crank = wheel_on_crank
        self.previous = None
        self.changed = self.received = float("-inf")
        self.rpm = None

    def notify(self, sender, data):
        if not data:
            return
        if data[0] & 2:
            offset = 7 if data[0] & 1 else 1
            fmt, mask = "<HH", 0xffff
        elif self.wheel_on_crank and data[0] & 1:
            # BK6LS mounted on a crank, advertising CSC wheel revolutions.
            offset, fmt, mask = 1, "<IH", 0xffffffff
        else:
            return
        if len(data) < offset + struct.calcsize(fmt):
            return
        sample = (*struct.unpack_from(fmt, data, offset), mask)
        now = time.monotonic()
        self.received = now
        if sample == self.previous:
            return
        self.rpm = 0.0
        if self.previous and self.previous[2] == mask and now - self.changed < 60:
            turns = (sample[0] - self.previous[0]) & mask
            ticks = (sample[1] - self.previous[1]) & 0xffff
            if ticks and 0 < turns * 61440 / ticks <= 250:
                self.rpm = turns * 61440 / ticks
        self.previous = sample
        self.changed = now

    def read(self, now):
        if self.rpm is None or now - self.received >= 10:
            return None
        # BK6LC reports about once per second. Allow for a packet with
        # no new turn when a slow revolution spans several reports.
        if not self.rpm:
            return 0.0
        # A revolution longer than the report interval can skip one
        # update entirely, even while the rider pedals steadily.
        timeout = 1.4 if self.rpm >= 60 else min(3.0, max(2.35, 60 / self.rpm + 0.45))
        return self.rpm if now - self.changed < timeout else 0.0


async def cadence_task(state, name, timeout):
    bleak = _import_bleak()
    while True:
        try:
            state.cadence_status = "searching"
            device = await bleak.BleakScanner.find_device_by_filter(
                lambda d, adv: any((n or "").strip().casefold() == name.casefold()
                                   for n in (adv.local_name, d.name)), timeout=timeout)
            if device:
                state.cadence_status = "connecting"
                async with bleak.BleakClient(device) as client:
                    sensor = CrankSensor(wheel_on_crank=name.upper().startswith("BK6LS-"))
                    state.cadence_status = "subscribing"
                    await asyncio.wait_for(client.start_notify(
                        "00002a5b-0000-1000-8000-00805f9b34fb", sensor.notify), 12)
                    state.sensor = sensor
                    state.cadence_status = "connected"
                    while client.is_connected:
                        await asyncio.sleep(0.5)
                    state.cadence_status = "lost"
            else:
                state.cadence_status = "missing"
        except Exception as exc:
            state.cadence_status = "notify_failed" if state.cadence_status == "subscribing" else "error"
            print(f"Cadence {name}: {exc}")
        finally:
            state.sensor = None
        await asyncio.sleep(5)


BAR_SERVICE = "6a15ca10-8f42-4cc7-98e5-34cdb00c06c0"
BAR_ANGLE = "6a15ca11-8f42-4cc7-98e5-34cdb00c06c0"


async def bar_task(state, name, timeout):
    bleak = _import_bleak()
    while True:
        try:
            state.bar_status = "searching"
            device = await bleak.BleakScanner.find_device_by_filter(
                lambda d, adv: BAR_SERVICE in adv.service_uuids, timeout=timeout)
            if not device:
                state.bar_status = "missing"
            else:
                state.bar_status = "connecting"
                async with bleak.BleakClient(device, timeout=10,
                        winrt={"use_cached_services": False}) as client:
                    state.bar_status = "subscribing"
                    state.bar_time = time.monotonic()
                    await asyncio.wait_for(client.start_notify(BAR_ANGLE, state.on_bar), 6)
                    while client.is_connected and time.monotonic() - state.bar_time < 2:
                        await asyncio.sleep(.1)
                    state.bar_status = "lost"
        except Exception as exc:
            state.bar_status = "error"
            print(f"Handlebar: {exc}")
        finally:
            state.bar_time = float("-inf")
        await asyncio.sleep(2)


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
        self.status = "idle"
        self.last_poll = time.monotonic()
        self.stop_requested = False
        self.session = ""
        self.sample_time = -10.0
        self.rpm = None
        self.cadence_time = -10.0
        self.watts = None
        self.power_time = float("-inf")
        self.kmh = None
        self.sensor = None
        self.cadence_status = "idle"
        self.devices = 0
        self.bar_status = "idle"
        self.bar_time = float("-inf")
        self.angle = self.steer = 0.

    def on_bar(self, sender, data):
        if len(data) != 4:
            return
        angle, axis = struct.unpack("<hh", data)
        self.bar_time = time.monotonic()
        self.bar_status = ("sensor_error" if angle == -32768 else
                           "center" if abs(angle) > 9000 else "connected")
        self.angle = angle / 100
        self.steer = max(-1., axis / 32767)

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
        # FTMS Indoor Bike Data lists optional fields in flag order.
        for flag, size in ((4, 2), (8, 2), (16, 3), (32, 2)):
            if flags & flag:
                offset += size
        if flags & 64 and len(data) >= offset + 2:
            watts = struct.unpack_from("<h", data, offset)[0]
            self.watts = None if watts in (-32768, 32767) else watts
            self.power_time = now

    def snapshot(self):
        now = time.monotonic()
        fresh = now - self.sample_time < 3
        bar = self.bar_status
        if bar == "connected" and now - self.bar_time > .25:
            bar = "lost"
        external = self.sensor.read(now) if self.sensor else None
        fallback = self.rpm if now - self.cadence_time < 3 else None
        return json.dumps(dict(status=self.status, control=self.control, grade=self.sent_grade,
                               rpm=external if external is not None else fallback,
                               external_cadence=external is not None,
                               cadence_status=self.cadence_status,
                               bar_status=bar, angle=self.angle if bar == "connected" else None,
                               steer=self.steer if bar == "connected" else 0.,
                               watts=self.watts if now - self.power_time < 3 else None,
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
        elif data == b"T110?" + self.state.session.encode() or (
                data[:4] == b"BLE?" and b"0" <= data[4:5] <= b"7"
                and data[5:] == self.state.session.encode()):
            self.state.devices = int(data[4:5]) if data.startswith(b"BLE?") else 1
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
            state.watts = None
            state.rpm = None
            if state.status == "connected":
                state.status = "reconnecting"
        print("Reconnecting in 3 s ...", flush=True)
        await asyncio.sleep(3.0)


async def device_loop(state, args, bit):
    while True:
        if not state.devices & bit:
            await asyncio.sleep(0.1)
            continue
        worker = {1: trainer_task, 2: cadence_task, 4: bar_task}[bit]
        name = args.name if bit == 1 else args.cadence
        task = asyncio.create_task(worker(state, name, args.scan_timeout))
        try:
            while state.devices & bit and not task.done():
                await asyncio.sleep(0.1)
        finally:
            task.cancel()
            await asyncio.gather(task, return_exceptions=True)
            if bit == 1:
                state.status = "idle"
            elif bit == 2:
                state.cadence_status = "idle"
            else:
                state.bar_status = "idle"


async def dry_run(state: BikeState) -> None:
    """Print the incoming stream without touching any BLE hardware."""
    while True:
        print(f"[dry-run] grade {state.grade:+5.1f}%  speed {state.speed:4.1f} km/h  "
              f"surface {state.surface}", flush=True)
        await asyncio.sleep(0.5)


def parse_args() -> argparse.Namespace:
    p = argparse.ArgumentParser(description="cycle_app UDP -> BLE FTMS bridge")
    p.add_argument("--game", default="", help="exit when game stops polling")
    p.add_argument("--cadence", default="BK6LC-0036851", help="Exact BLE cadence sensor name")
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
            if not args.game:
                state.devices = 3
            task = asyncio.gather(*(device_loop(state, args, bit) for bit in (1, 2, 4)))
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
