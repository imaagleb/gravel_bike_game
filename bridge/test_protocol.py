"""Self-test for the UDP <-> FTMS packet formats (no hardware, no bleak needed).

Run:  python test_protocol.py
"""

import asyncio
import socket
import struct

from bridge import (
    BikeState,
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
        assert state.surface == 1 and state.dirty
        print("UDP receive OK:", state.grade, state.speed, state.surface)

    asyncio.run(scenario())


if __name__ == "__main__":
    test_sim_packet()
    test_clamping()
    test_udp_format()
    test_udp_receive()
    print("ALL OK")
