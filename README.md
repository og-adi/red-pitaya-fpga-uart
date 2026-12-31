# Red Pitaya FPGA — 8-Bit UART (`8N1`)

Synthesizable, exhaustively verified **8N1 UART** (`125 MHz` clock, `115,200` baud default) targeting **Red Pitaya STEMlab 125-14** (`Zynq-7010` / `Zynq-7020`), with **committed simulation logs, VCD waveform captures, annotated plots, Yosys Xilinx 7-series synthesis reports, automated GitHub Actions CI, turnkey deployment scripts for `rp-f0a15a.local`, and full engineering defense documentation**.

> **Honest verification boundary:** All RTL simulation (`iverilog 12.0 -Wall -g2012`), exhaustive byte/glitch/drift sweeps, VCD captures, and pre-implementation Xilinx 7-series synthesis (`yosys 0.33 synth_xilinx -family xc7`) were **executed and verified directly** (see `results/`). Physical bitstream generation (Vivado) and live flashing/testing on **`rp-f0a15a.local`** are scripted and ready to run on your local lab machine (this repository was verified in a cloud environment without direct LAN access to `rp-f0a15a.local`).

---

## Verified Simulation Waveforms

Generated directly from [results/uart_waveform_capture.vcd](results/uart_waveform_capture.vcd) produced by [tb/tb_uart_comprehensive.v](tb/tb_uart_comprehensive.v):

![Red Pitaya 8N1 UART Simulation Waveforms](results/uart_waveforms.png)

## Empirical Baud-Rate Drift Tolerance (`125 MHz`, `CLKS_PER_BIT = 1085`)

![Empirical RX Baud-Rate Drift Tolerance](results/baud_tolerance.png)

---

## Claims & Defense Summary

| Claim | Measured Evidence | Artifact |
| --- | --- | --- |
| **100% 8-bit frame correctness** | **256 / 256** bytes (`0x00..0xFF`) echoed accurately and latched on `led_o[7:0]` | [results/sim_stdout.txt](results/sim_stdout.txt) |
| **Zero-gap back-to-back handling** | **4 / 4** consecutive bytes transmitted with zero idle gap echoed intact via 1-byte pending buffer | [results/sim_stdout.txt](results/sim_stdout.txt) |
| **Glitch immunity** | **9 / 9** sub-half-bit low pulses (`1..9` clocks, `HALF_BIT=10`) rejected with zero false triggers | [results/verification_summary.json](results/verification_summary.json) |
| **Framing-error detection & recovery** | Forced `STOP=0` asserts `rx_frame_err_o`, suppresses `rx_valid_o`, and next byte `0x5A` recovers cleanly | [results/uart_waveforms.png](results/uart_waveforms.png) |
| **Exact Red Pitaya clock accuracy** | `125 MHz / 1085 = 115,207.37` baud (**`+0.00640%`** error); **6 / 6** exact-rate loopback bytes pass | [results/baud_accuracy_table.csv](results/baud_accuracy_table.csv) |
| **Clock-drift robustness** | **24 / 25** drift points passed across `-6.0%..+6.0%`; fails at `-6.0%` (`0x25`) right past theoretical `±5.26%` limit | [results/baud_tolerance.png](results/baud_tolerance.png) |
| **Ultra-low FPGA footprint** | `uart_echo`: **100 LUTs, 90 FFs, 16 CARRY4, 0 BRAM, 0 DSP** (**< 0.6%** of Z7010 LUTs) | [results/yosys_xilinx_synth.txt](results/yosys_xilinx_synth.txt) |
| **Zero lint / elaboration issues** | `iverilog -Wall -g2012`: **0 warnings**; Yosys `CHECK`: **0 problems** | [.github/workflows/ci.yml](.github/workflows/ci.yml) |
| **Official Red Pitaya pinout** | Pins verified verbatim from `RedPitaya/RedPitaya-FPGA` `sdc/red_pitaya.xdc` (`G17`, `G18`, `U18/U19`, `F16..J14`) | [constraints/red_pitaya_uart.xdc](constraints/red_pitaya_uart.xdc) |

For full mathematical derivations, trade-offs, limitations, and reviewer/viva Q&A, see **[docs/DESIGN_AND_DEFENSE.md](docs/DESIGN_AND_DEFENSE.md)**.

---

## Pre-Implementation Resource Utilization (Yosys `0.33 synth_xilinx -family xc7`)

> *Pre-implementation estimates via open-source Yosys before Vivado place-and-route. Zynq-7010 (`xc7z010clg400-1`) has `17,600` LUTs and `35,200` FFs; Zynq-7020 has `53,200` LUTs and `106,400` FFs.*

| Module | LUT2–6 | FFs (`FDRE`/`FDSE`) | `CARRY4` | `MUXF7`/`F8` | BRAM | DSP | Estimated LCs | % of Z7010 LUTs |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `uart_tx` | 17 | 26 (`25`/`1`) | 4 | 0 / 0 | 0 | 0 | 14 | 0.10% |
| `uart_rx` | 68 | 38 (`36`/`2`) | 12 | 15 / 7 | 0 | 0 | 61 | 0.39% |
| **`uart_echo` (full top core)** | **100** | **90 (`87`/`3`)** | **16** | **16 / 7** | **0** | **0** | **76** | **0.57%** |

*Raw report: [results/yosys_xilinx_synth.txt](results/yosys_xilinx_synth.txt).*

---

## Repository Structure

```text
red-pitaya-fpga-uart/
├── rtl/
│   ├── uart_tx.v                  # Parameterized 8N1 transmitter (LSB-first)
│   ├── uart_rx.v                  # 8N1 receiver (2-FF sync, mid-bit reject, frame err)
│   ├── uart_echo.v                # Portable echo core + 1-byte buffer + LED readout
│   └── red_pitaya_uart_top.v      # STEMlab 125-14 top (IBUFGDS+BUFG, POR, E1, LEDs)
├── tb/
│   ├── tb_uart.v                  # Fast CI sanity testbench (14 checks)
│   └── tb_uart_comprehensive.v    # Exhaustive 256-byte + burst + glitch + drift suite
├── constraints/
│   └── red_pitaya_uart.xdc        # Verified Red Pitaya 125-14 XDC pin constraints
├── scripts/
│   ├── build_vivado.tcl           # Vivado batch build (Z7010 default / Z7020 arg)
│   ├── generate_evidence.py       # Rebuilds CSV, JSON & PNG plots from VCD + stdout
│   ├── deploy_to_rp.ps1           # Windows PowerShell deploy script (rp-f0a15a.local)
│   ├── deploy_to_rp.sh            # Linux/macOS bash deploy script (rp-f0a15a.local)
│   └── rp_uart_hardware_check.py  # Live SSH probe + 256-byte pyserial echo verifier
├── results/
│   ├── sim_stdout.txt             # Verbatim Icarus Verilog simulation log
│   ├── verification_summary.json  # Machine-readable test results & sweep arrays
│   ├── baud_accuracy_table.csv    # Baud error across 9600 .. 1,000,000 baud
│   ├── yosys_xilinx_synth.txt     # Verbatim Yosys XC7 synthesis report
│   ├── uart_waveform_capture.vcd  # Open in GTKWave or re-plot with Python
│   ├── uart_waveforms.png         # Annotated waveform diagram
│   └── baud_tolerance.png         # Empirical baud-drift pass/fail chart
├── docs/
│   ├── DESIGN_AND_DEFENSE.md      # Full mathematical defense, trade-offs & viva Q&A
│   └── HARDWARE_DEPLOYMENT.md     # Step-by-step deploy guide for rp-f0a15a.local
└── .github/workflows/ci.yml       # Automated simulation CI on every push/PR
```

---

## Quick Start

### 1. Reproduce Simulation & Evidence Plots (Any OS)

```bash
iverilog -Wall -g2012 -o /tmp/tb_uart_comp \
  rtl/uart_tx.v rtl/uart_rx.v rtl/uart_echo.v tb/tb_uart_comprehensive.v
vvp /tmp/tb_uart_comp | tee results/sim_stdout.txt
python3 scripts/generate_evidence.py
```

### 2. Build & Deploy to `rp-f0a15a.local` (Windows PowerShell)

```powershell
# Auto-locate Vivado, build bitstream, probe rp-f0a15a.local, and upload:
.\scripts\deploy_to_rp.ps1 -HostName rp-f0a15a.local

# Add -Part xc7z020clg400-1 if `monitor -f` reports z20
# Add -SerialPort COM5 to run the live 256-byte hardware echo test and save JSON/CSV
```

See **[docs/HARDWARE_DEPLOYMENT.md](docs/HARDWARE_DEPLOYMENT.md)** for full OS 1.x / 2.x loading instructions (`overlay.sh`, `fpgautil`, `/dev/xdevcfg`), `bootgen` `.bit → .bit.bin` conversion, 3.3 V E1 wiring, and reverting to the factory Red Pitaya FPGA.
