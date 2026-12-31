#!/usr/bin/env python3
"""Convert a Xilinx Vivado .bit file to Linux Zynq FPGA Manager .bin format.

Strips the .bit TLV header before the dummy 0xFF sync sequence and byte-swaps
every 32-bit word (matching ``bootgen -arch zynq -process_bitstream bin`` and
Red Pitaya's factory ``/opt/redpitaya/fpga/z10_125/v0.94/fpga.bin``).
"""

from __future__ import annotations

import pathlib
import struct
import sys


def convert(src: pathlib.Path, dst: pathlib.Path) -> int:
    data = src.read_bytes()
    marker = b"\xff\xff\xff\xff\xff\xff\xff\xff\x00\x00\x00\xbb"
    idx = data.find(marker)
    if idx < 0:
        raise SystemExit(f"Could not find Xilinx sync marker in {src}")
    # Include all contiguous leading 0xFF dummy words (up to 64 bytes)
    start = idx
    while start >= 4 and data[start - 4 : start] == b"\xff\xff\xff\xff":
        start -= 4
    payload = data[start:]
    if len(payload) % 4:
        payload += b"\x00" * (4 - (len(payload) % 4))
    swapped = b"".join(struct.pack("<I", word) for (word,) in struct.iter_unpack(">I", payload))
    dst.write_bytes(swapped)
    return len(swapped)


def main() -> int:
    if len(sys.argv) != 3:
        print("Usage: python scripts/bit_to_fpga_bin.py <input.bit> <output.bin>")
        return 2
    src, dst = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
    n = convert(src, dst)
    print(f"Wrote {n} bytes -> {dst}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
