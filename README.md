# Red Pitaya FPGA — 8-Bit UART (`8N1`)

Synthesizable, exhaustively verified **8N1 UART** (`125 MHz` clock, `115,200` baud default) targeting **Red Pitaya STEMlab 125-14** (`Zynq-7010` / `Zynq-7020`), with **committed simulation logs, VCD waveform captures, annotated plots, Yosys Xilinx 7-series synthesis reports, automated GitHub Actions CI, turnkey deployment scripts for `rp-f0a15a.local`, and full engineering defense documentation**.

> **Verification status:** RTL simulation (`iverilog 12.0 -Wall -g2012`), exhaustive byte/glitch/drift sweeps, VCD captures, pre-implementation synthesis (`yosys 0.33 synth_xilinx -family xc7`), **full Vivado 2025.1 implementation + bitstream generation on `xc7z010clg400-1` (0 errors, 0 critical warnings, 0 DRC errors, `WNS = +3.956 ns`, `WHS = +0.160 ns`)**, **AND live hardware execution on `rp-f0a15a.local` (`z10_125`, kernel `6.12.0-redpitaya`, `ID_REG = 0x55415254`, `256 / 256` bytes passed via `/dev/mem` internal loopback at `115,207.37` baud, mean `96.81 µs`)** are complete and recorded in `results/`. Next optional step: physical E1 jumper loopback (`--mode external`).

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
| **Vivado 2025.1 timing closure (`xc7z010clg400-1`)** | **`WNS = +3.956 ns` (`TNS = 0.000 ns`)**, **`WHS = +0.160 ns` (`THS = 0.000 ns`)** → `Fmax ≈ 247.3 MHz` (**nearly 2×** `125 MHz`) | [results/vivado_post_impl_summary.json](results/vivado_post_impl_summary.json) |
| **Ultra-low FPGA footprint (Vivado vs. Yosys)** | Vivado: **99 LUTs, 97 FFs, 0 BRAM, 0 DSP** (**0.56%** Z7010 LUTs); Yosys predicted **100 LUTs, 90 FFs** | [results/yosys_xilinx_synth.txt](results/yosys_xilinx_synth.txt) |
| **Clean bitstream & DRC** | `Bitgen Completed Successfully` (**0 errors, 0 critical warnings, 0 DRC errors, 0 failed nets**) | [results/vivado_post_impl_summary.json](results/vivado_post_impl_summary.json) |
| **Official Red Pitaya pinout** | Pins verified verbatim from `RedPitaya/RedPitaya-FPGA` `sdc/red_pitaya.xdc` (`G17`, `G18`, `U18/U19`, `F16..J14`) | [constraints/red_pitaya_uart.xdc](constraints/red_pitaya_uart.xdc) |
| **Live hardware proof (`rp-f0a15a.local`)** | **`ID_REG = 0x55415254`**, **`256 / 256`** bytes passed (`rx_count_hw = 256`), `115,207.37` baud, mean **`96.81 µs`** (`86.80 µs` wire + `~10.0 µs` poll), **0 resets** | [results/hardware/axi_uart_internal_20260623T004239Z.json](results/hardware/axi_uart_internal_20260623T004239Z.json) |

For full mathematical derivations, trade-offs, limitations, and reviewer/viva Q&A, see **[docs/DESIGN_AND_DEFENSE.md](docs/DESIGN_AND_DEFENSE.md)**.

---

## Resource Utilization — Yosys Pre-Impl vs. Vivado 2025.1 Post-Synth (`xc7z010clg400-1`)

> *Zynq-7010 (`xc7z010clg400-1`) provides `17,600` LUTs and `35,200` FFs (`80` DSPs, `120` RAMB18 eq.).*

| Design / Tool | LUTs | FFs (`FDRE`/`FDSE`) | `CARRY4` | BRAM | DSP | I/O | % of Z7010 LUTs |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `uart_tx` (Yosys 0.33) | 17 | 26 (`25`/`1`) | 4 | 0 | 0 | — | 0.10% |
| `uart_rx` (Yosys 0.33) | 68 | 38 (`36`/`2`) | 12 | 0 | 0 | — | 0.39% |
| `uart_echo` (Yosys 0.33) | 100 | 90 (`87`/`3`) | 16 | 0 | 0 | — | 0.57% |
| **`red_pitaya_uart_top` (Vivado 2025.1)** | **99** | **97 (`94`/`3`)** | **0** | **0** | **0** | `1 IBUF, 1 IBUFGDS, 9 OBUF, 1 BUFG` | **0.56%** |
| **`uart_axi_lite` (Yosys 0.33, PS7 AXI4-Lite)** | **240** | **195 (`186`/`9`)** | **38** | **0** | **0** | AXI4-Lite (`0x40000000`) | **1.36%** |

- **Post-route Vivado 2025.1 timing (`125 MHz` / `8.000 ns`):** `WNS = +3.956 ns`, `TNS = 0.000 ns`, `WHS = +0.160 ns`, `THS = 0.000 ns`, vertical routing `0.039%`, horizontal routing `0.039%`.
- **Cross-tool agreement:** Yosys pre-implementation synthesis matched Vivado 2025.1 within **1 LUT** (`100` vs. `99`), validating our open-source verification pipeline.
- **AXI4-Lite simulation (`tb_uart_axi_lite.v`, `-Wall -g2012`):** `ID_REG = 0x55415254` (`"UART"`), default `BAUD_DIV = 1085`, **256 / 256** internal loopback bytes, **4 / 4** external pin loopback bytes, **0 warnings**.
- *Raw artifacts: [results/yosys_xilinx_synth.txt](results/yosys_xilinx_synth.txt) · [results/yosys_axi_lite_synth.txt](results/yosys_axi_lite_synth.txt) · [results/vivado_post_impl_summary.json](results/vivado_post_impl_summary.json).*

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
