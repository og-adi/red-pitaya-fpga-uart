#!/usr/bin/env python3
"""On-board Zynq /dev/mem verifier for uart_axi_lite (base 0x40000000).

Run this *directly on the Red Pitaya* (over SSH) after loading rp_uart_ps.bin!
Zero external dependencies (pure Python stdlib).

Examples:
    # Zero-cable internal loopback test (256/256 bytes):
    python3 rp_uart_mmio_test.py --mode internal

    # Physical pin loopback test (jumper wire DIO0_P/G17 <-> DIO0_N/G18):
    python3 rp_uart_mmio_test.py --mode external
"""

from __future__ import annotations

import argparse
import csv
import json
import mmap
import struct
import time
from datetime import datetime, timezone
from pathlib import Path

BASE_ADDR = 0x4000_0000
MAP_SIZE = 0x1000
REG_TX_DATA = 0x00
REG_RX_DATA = 0x04
REG_STATUS = 0x08
REG_CONTROL = 0x0C
REG_BAUDDIV = 0x10
REG_ID = 0x14
EXPECTED_ID = 0x5541_5254  # "UART"


class AXIUart:
    def __init__(self, base: int = BASE_ADDR) -> None:
        self._fd = open("/dev/mem", "r+b", buffering=0)
        self._mem = mmap.mmap(self._fd.fileno(), MAP_SIZE, offset=base)

    def close(self) -> None:
        self._mem.close()
        self._fd.close()

    def read32(self, offset: int) -> int:
        return struct.unpack("<I", self._mem[offset : offset + 4])[0]

    def write32(self, offset: int, value: int) -> None:
        self._mem[offset : offset + 4] = struct.pack("<I", value & 0xFFFF_FFFF)


def main() -> int:
    parser = argparse.ArgumentParser(description="Test Red Pitaya AXI4-Lite FPGA UART via /dev/mem.")
    parser.add_argument("--mode", choices=["internal", "external"], default="internal")
    parser.add_argument("--baud-div", type=int, default=1085, help="1085 => 115,207 baud @ 125 MHz")
    parser.add_argument("--out-dir", default="/root/uart_hw_results")
    args = parser.parse_args()

    out_dir = Path(args.out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")

    uart = AXIUart()
    try:
        id_val = uart.read32(REG_ID)
        if id_val != EXPECTED_ID:
            raise SystemExit(
                f"ID_REG mismatch: expected 0x{EXPECTED_ID:08X} ('UART'), got 0x{id_val:08X}. "
                "Is rp_uart_ps.bin loaded?"
            )

        # Soft reset + configure baud divider + mode
        uart.write32(REG_CONTROL, 0x0000_0001)
        uart.write32(REG_BAUDDIV, args.baud_div)
        ctrl = 0x0000_0002 if args.mode == "internal" else 0x0000_0000
        uart.write32(REG_CONTROL, ctrl)

        rows = []
        passed = 0
        latencies_us = []
        for val in range(256):
            # Wait if TX still busy
            t_dead = time.monotonic() + 0.1
            while (uart.read32(REG_STATUS) & 0x1) and time.monotonic() < t_dead:
                pass
            t0 = time.perf_counter()
            uart.write32(REG_TX_DATA, val)
            st = 0
            t_dead = time.monotonic() + 0.1
            while time.monotonic() < t_dead:
                st = uart.read32(REG_STATUS)
                if st & 0x2:
                    break
            dt_us = (time.perf_counter() - t0) * 1e6
            rx = uart.read32(REG_RX_DATA) & 0xFF
            frame_err = bool(st & 0x4)
            ok = bool(st & 0x2) and (not frame_err) and (rx == val)
            if ok:
                passed += 1
                latencies_us.append(dt_us)
            rows.append(
                {
                    "tx_hex": f"0x{val:02X}",
                    "rx_hex": f"0x{rx:02X}",
                    "frame_err": int(frame_err),
                    "pass": int(ok),
                    "latency_us": f"{dt_us:.2f}",
                }
            )

        final_status = uart.read32(REG_STATUS)
        rx_count = (final_status >> 16) & 0xFFFF
        baud_actual = 125_000_000.0 / args.baud_div
        report = {
            "timestamp_utc": stamp,
            "mode": args.mode,
            "id_reg": f"0x{id_val:08X}",
            "baud_div": args.baud_div,
            "actual_baud": round(baud_actual, 2),
            "bytes_tested": 256,
            "bytes_passed": passed,
            "rx_count_hw": rx_count,
            "mean_latency_us": round(sum(latencies_us) / len(latencies_us), 2)
            if latencies_us
            else None,
            "max_latency_us": round(max(latencies_us), 2) if latencies_us else None,
        }
    finally:
        uart.close()

    csv_path = out_dir / f"axi_uart_{args.mode}_{stamp}.csv"
    with csv_path.open("w", newline="", encoding="utf-8") as fh:
        w = csv.DictWriter(fh, fieldnames=["tx_hex", "rx_hex", "frame_err", "pass", "latency_us"])
        w.writeheader()
        w.writerows(rows)

    json_path = out_dir / f"axi_uart_{args.mode}_{stamp}.json"
    json_path.write_text(json.dumps(report, indent=2), encoding="utf-8")
    print(json.dumps(report, indent=2))
    print(f"Saved: {json_path}\nSaved: {csv_path}")
    return 0 if passed == 256 else 1


if __name__ == "__main__":
    raise SystemExit(main())
