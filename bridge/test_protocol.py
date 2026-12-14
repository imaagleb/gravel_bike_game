"""Self-test for the UDP <-> FTMS packet formats (no hardware, no bleak needed).

Run:  python test_protocol.py
"""

import asyncio
import json
import socket
import struct
from types import SimpleNamespace

from bridge import (
    BikeState,
    CrankSensor,
    send_loop,
    select_device,
    MAX_GRADE_PCT,
    OP_SET_SIM_PARAMS,
    _UDPProtocol,
    build_sim_packet,
)


def test_sim_packet() -> None:
    pkt = build_sim_packet(4.5)
    assert len(pkt) == 7, pkt
    assert pkt[0] == OP_SET_SIM_PARAMS
    wind, grade, crr, cw = struct.unpack_from("<H h B B", pkt, 1)
    assert wind == 0
    assert grade == 450, grade              # 4.5 % -> 450 (0.01 % units)
    assert crr == 40 and cw == 51
    print("FTMS 0x11 packet OK:", pkt.hex(" "))


def test_clamping() -> None:
    hi = struct.unpack_from("<h", build_sim_packet(99.0), 3)[0]
    lo = struct.unpack_from("<h", build_sim_packet(-99.0), 3)[0]
    assert hi == int(MAX_GRADE_PCT * 100), hi
    assert lo == -int(MAX_GRADE_PCT * 100), lo
    print("clamp OK:", hi, lo)


def test_udp_format() -> None:
    # exactly what Godot's game.gd emits (little-endian float32/uint32)
    data = struct.pack("<ffI", 4.5, 23.4, 2)
    assert len(data) == 12
    g, v, s = struct.unpack_from("<ffI", data, 0)
    assert abs(g - 4.5) < 1e-5 and abs(v - 23.4) < 1e-3 and s == 2
    print("UDP format OK:", data.hex(" "))


def test_udp_receive() -> None:
    async def scenario() -> None:
        state = BikeState()
        loop = asyncio.get_running_loop()
        transport, _ = await loop.create_datagram_endpoint(
            lambda: _UDPProtocol(state), local_addr=("127.0.0.1", 5006))
        sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        try:
            sock.sendto(struct.pack("<ffI", 4.5, 25.0, 1), ("127.0.0.1", 5006))
            await asyncio.sleep(0.2)
        finally:
            transport.close()
            sock.close()
        assert abs(state.grade - 4.5) < 1e-4, state.grade
        assert state.surface == 1 and state.last_road > 0
        print("UDP receive OK:", state.grade, state.speed, state.surface)

    asyncio.run(scenario())


def test_speed():
    state = BikeState()
    state.on_bike_data(None, b"\x00")
    assert state.kmh is None
    state.on_bike_data(None, struct.pack("<HHH", 4, 2345, 180))
    state.on_bike_data(None, struct.pack("<HH", 1, 150))
    assert state.kmh == 23.45 and state.rpm == 90
    state.on_bike_data(None, struct.pack("<HHH", 7, 1000, 155))
    assert state.rpm == 77.5 and state.kmh == 23.45
    state.on_bike_data(None, struct.pack("<HH", 5, 0))
    assert state.rpm == 0
    state.sample_time -= 4
    assert b'"kmh": null' in state.snapshot()
    state.on_bike_data(None, bytes(4))
    assert state.kmh == 0


class FakeTrainer:
    properties = ["write", "indicate"]
    is_connected = True

    def __init__(self):
        self.services = self
        self.commands = []
        self.deny_once = True

    def get_characteristic(self, uuid):
        return self

    async def start_notify(self, char, callback):
        self.notify = callback

    async def write_gatt_char(self, char, packet, response):
        assert response
        self.commands.append(packet)
        result = 1
        if packet[0] == OP_SET_SIM_PARAMS and self.deny_once:
            self.deny_once = False
            result = 5
        self.notify(self, bytes([0x80, packet[0], result]))


async def test_resistance():
    client = FakeTrainer()
    state = BikeState()
    task = asyncio.create_task(send_loop(client, state))
    try:
        for i in range(35):
            state.update(9.0, 20, 1)
            await asyncio.sleep(.05)
            if state.control == "confirmed":
                break
        assert state.sent_grade == 6 and state.control == "confirmed"
        assert client.commands.count(bytes([0])) == 2
        state.update(-3.75, 22, 1)
        await asyncio.sleep(.25)
        assert client.commands[-1] == build_sim_packet(-3.75)
        await asyncio.sleep(1)
        assert client.commands[-1] == build_sim_packet(0)
    finally:
        task.cancel()
        await asyncio.gather(task, return_exceptions=True)
    print("Resistance, control recovery and timeout OK")


def test_selection():
    generic = SimpleNamespace(name="Magene T110")
    target = SimpleNamespace(name=None)
    devices = {1: (generic, SimpleNamespace(local_name=None))}
    assert select_device(devices, "T110") is generic
    devices[2] = (target, SimpleNamespace(local_name="12268-5"))
    assert select_device(devices, "T110") is target
    assert select_device(devices, "Magene") is generic
    assert select_device(devices, "other") is None


def test_bar():
    state = BikeState()
    state.on_bar(None, struct.pack("<hh", -1250, -16384))
    data = json.loads(state.snapshot())
    assert data["angle"] == -12.5 and abs(data["steer"] + .5) < .001
    state.bar_time -= .3
    assert json.loads(state.snapshot())["steer"] == 0
    state.on_bar(None, struct.pack("<hh", 3200, 32767))
    assert json.loads(state.snapshot())["steer"] == 1
    state.on_bar(None, struct.pack("<hh", -32768, 32767))
    assert json.loads(state.snapshot())["steer"] == 0


def test_power():
    state = BikeState()
    def watts():
        return json.loads(state.snapshot())["watts"]
    assert watts() is None
    state.on_bike_data(None, bytes.fromhex("4000000000000000030000001c00e803"))
    assert watts() == 0
    state.on_bike_data(None, struct.pack("<HHh", 64, 2500, 248))
    assert watts() == 248 and state.kmh == 25
    state.on_bike_data(None, struct.pack("<HHHH3xhh", 127, 2100, 180, 160, 12, 321))
    assert watts() == 321 and state.rpm == 90
    state.power_time -= 4
    assert watts() is None


def test_crank():
    bk = CrankSensor(wheel_on_crank=True)
    bk.notify(None, bytes.fromhex("010c000000d645"))
    assert bk.rpm == 0
    bk.notify(None, struct.pack("<BIH", 1, 15, 0x45d6 + 2048))
    assert bk.rpm == 90
    assert bk.read(bk.changed + 1.25) == 90
    assert bk.read(bk.changed + 1.45) == 0
    bk.notify(None, struct.pack("<BIH", 1, 16, 0x45d6 + 3072))
    assert bk.rpm == 60
    bk.notify(None, struct.pack("<BIH", 1, 17, 0x45d6 + 5120))
    assert bk.read(bk.changed + 2.1) == 30
    bk.notify(None, struct.pack("<BIH", 1, 18, 0x45d6 + 6350))
    assert 49 < bk.read(bk.changed + 2.1) < 51
    state = BikeState()
    state.on_bike_data(None, struct.pack("<HHH", 4, 2000, 160))
    state.sensor = sensor = CrankSensor()
    sensor.notify(None, bytes([2]))
    sensor.notify(None, bytes(11))
    assert json.loads(state.snapshot())["rpm"] == 80
    sensor.notify(None, struct.pack("<BHH", 2, 65535, 65000))
    packet = struct.pack("<B6xHH", 3, 0, 488)
    sensor.notify(None, packet)
    assert json.loads(state.snapshot())["rpm"] == 60
    sensor.changed -= 4
    sensor.notify(None, packet)
    assert json.loads(state.snapshot())["rpm"] == 0
    sensor.received -= 11
    assert json.loads(state.snapshot())["rpm"] == 80


if __name__ == "__main__":
    test_bar()
    test_power()
    test_crank()
    test_selection()
    asyncio.run(test_resistance())
    test_speed()
    test_sim_packet()
    test_clamping()
    test_udp_format()
    test_udp_receive()
    print("ALL OK")
