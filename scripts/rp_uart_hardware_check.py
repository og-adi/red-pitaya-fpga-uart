#!/usr/bin/env python3
"""Live hardware probe & 256-byte UART loopback verifier for Red Pitaya.

Defaults to ``rp-f0a15a.local``. Run this on a machine on the same LAN as the
Red Pitaya after flashing ``red_pitaya_uart_top.bit``.

Examples:
    # Check board model, OS version, and loaded FPGA over SSH:
    python scripts/rp_uart_hardware_check.py --host rp-f0a15a.local

    # Run exhaustive 256-byte loopback test over a 3.3 V USB-to-UART adapter:
    python scripts/rp_uart_hardware_check.py --host rp-f0a15a.local --serial-port COM5
"""

from __future__ import annotations

import argparse
import csv
import json
import subprocess
import time
from datetime import datetime, timezone
from pathlib import Path


def probe_red_pitaya_ssh(host: str, user: str = "root", timeout_s: int = 8) -> dict[str, str]:
    """Query Red Pitaya model, OS version, kernel, and currently loaded FPGA image."""
    remote_cmd = (
        "echo MODEL=$(/opt/redpitaya/bin/monitor -f 2>/dev/null || echo unknown); "
        "echo OS_VER=$(cat /opt/redpitaya/fpga/version.txt 2>/dev/null || echo unknown); "
        "echo KERNEL=$(uname -r); "
        "echo LOADED_FPGA=$(cat /tmp/loaded_fpga.inf 2>/dev/null || echo unknown); "
        "echo FPGA_MGR=$(cat /sys/class/fpga_manager/fpga0/state 2>/dev/null || echo n/a)"
    )
    proc = subprocess.run(
        [
            "ssh",
            "-o",
            f"ConnectTimeout={timeout_s}",
            "-o",
            "StrictHostKeyChecking=accept-new",
            f"{user}@{host}",
            remote_cmd,
        ],
        capture_output=True,
        text=True,
        check=False,
    )
    if proc.returncode != 0:
        return {
            "ssh_status": "error",
            "error": (proc.stderr or proc.stdout).strip(),
        }
    info: dict[str, str] = {"ssh_status": "ok"}
    for line in proc.stdout.splitlines():
        if "=" in line:
            k, v = line.split("=", 1)
            info[k.strip().lower()] = v.strip()
    return info


def run_serial_echo_test(
    port: str,
    baud: int = 115_200,
    timeout_s: float = 0.5,
) -> dict[str, object]:
    """Send all 256 bytes (0x00..0xFF) over serial and verify exact FPGA echo."""
    try:
        import serial  # type: ignore[import-untyped]
    except ImportError as exc:
        raise SystemExit(
            "pyserial is required for --serial-port tests. Install with: pip install pyserial"
        ) from exc

    rows: list[dict[str, object]] = []
    passed = 0
    latencies_ms: list[float] = []
    with serial.Serial(port, baudrate=baud, bytesize=8, parity="N", stopbits=1, timeout=timeout_s) as ser:
        ser.reset_input_buffer()
        for val in range(256):
            tx = bytes([val])
            t0 = time.perf_counter()
            ser.write(tx)
            ser.flush()
            rx = ser.read(1)
            dt_ms = (time.perf_counter() - t0) * 1000.0
            ok = rx == tx
            if ok:
                passed += 1
                latencies_ms.append(dt_ms)
            rows.append(
                {
                    "tx_hex": f"0x{val:02X}",
                    "rx_hex": f"0x{rx[0]:02X}" if rx else "TIMEOUT",
                    "pass": int(ok),
                    "roundtrip_ms": f"{dt_ms:.4f}",
                }
            )

    return {
        "serial_port": port,
        "baud": baud,
        "bytes_tested": 256,
        "bytes_passed": passed,
        "bit_error_rate_frames": (256 - passed) / 256.0,
        "mean_roundtrip_ms": sum(latencies_ms) / len(latencies_ms) if latencies_ms else None,
        "max_roundtrip_ms": max(latencies_ms) if latencies_ms else None,
        "rows": rows,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description="Verify Red Pitaya FPGA UART on hardware.")
    parser.add_argument("--host", default="rp-f0a15a.local")
    parser.add_argument("--user", default="root")
    parser.add_argument("--serial-port", default=None, help="e.g. COM5 or /dev/ttyUSB0")
    parser.add_argument("--baud", type=int, default=115_200)
    parser.add_argument("--out-dir", default="results/hardware")
    args = parser.parse_args()

    out_dir = Path(args.out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")

    report: dict[str, object] = {
        "timestamp_utc": stamp,
        "host": args.host,
        "ssh_probe": probe_red_pitaya_ssh(args.host, user=args.user),
    }

    if args.serial_port:
        serial_res = run_serial_echo_test(args.serial_port, baud=args.baud)
        rows = serial_res.pop("rows")
        report["serial_echo"] = serial_res
        csv_path = out_dir / f"hardware_echo_{stamp}.csv"
        with csv_path.open("w", newline="", encoding="utf-8") as fh:
            writer = csv.DictWriter(fh, fieldnames=["tx_hex", "rx_hex", "pass", "roundtrip_ms"])
            writer.writeheader()
            writer.writerows(rows)  # type: ignore[arg-type]
        print(f"Saved hardware echo CSV: {csv_path}")

    json_path = out_dir / f"hardware_report_{stamp}.json"
    json_path.write_text(json.dumps(report, indent=2), encoding="utf-8")
    print(f"Saved hardware report:   {json_path}")
    print(json.dumps(report, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
