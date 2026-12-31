# Red Pitaya FPGA — 8-Bit UART (`8N1`)

Synthesizable, exhaustively verified **8N1 UART** (`125 MHz` clock, `115,200` baud default) targeting **Red Pitaya STEMlab 125-14** (`Zynq-7010` / `Zynq-7020`), with **committed simulation logs, VCD waveform captures, annotated plots, Yosys Xilinx 7-series synthesis reports, automated GitHub Actions CI, turnkey deployment scripts for `rp-f0a15a.local`, and full engineering defense documentation**.

> **Verification status:** RTL simulation (`iverilog 12.0 -Wall -g2012`), exhaustive byte/glitch/drift sweeps, VCD captures, pre-implementation synthesis (`yosys 0.33 synth_xilinx -family xc7`), **raw Vivado 2025.1 post-route reports for BOTH standalone PL (`73` Slice LUTs, `97` FFs, `WNS = +3.958 ns`) and the full Zynq PS7 + AXI4-Lite SoC (`690` Slice LUTs, `768` FFs, `WNS = +0.310 ns`, `0` failing endpoints)**, **and live hardware verification on `rp-f0a15a.local` (`z10_125`, kernel `6.12.0-redpitaya`, `ID_REG = 0x55415254`, `256 / 256` bytes passed via `/dev/mem` internal loopback at `115,207.37` baud)** are complete and committed in `results/`. The committed `--mode external` capture recorded `0 / 256` with `frame_err = 0` and `rx_count_hw = 0` (~`100 ms` timeout per byte, confirming `PULLUP TRUE` idle immunity on an open/unbridged `DIO0_N` pin); physical jumper loopback (`DIO0_P [G17] ↔ DIO0_N [G18]`) still needs a re-run with the pins bridged.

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
| **Vivado 2025.1 timing — standalone PL** | **`WNS = +3.958 ns` (`0/244` fail)**, **`WHS = +0.160 ns`**, **`WPWS = +3.500 ns`** → `Fmax ≈ 247.4 MHz` (**nearly 2×** `125 MHz`) | [standalone_timing_summary.rpt](results/vivado/standalone_timing_summary.rpt) |
| **Vivado 2025.1 timing — PS7 + AXI4-Lite SoC** | **`WNS = +0.310 ns` (`0/1,739` fail)**, **`WHS = +0.019 ns`**, **`WPWS = +3.020 ns`** (`0/771`) → **all constraints MET** (`Fmax ≈ 130.0 MHz`) | [ps_timing_summary.rpt](results/vivado/ps_timing_summary.rpt) |
| **Ultra-low FPGA footprint (Vivado vs. Yosys)** | Standalone: **`73` Slice LUTs (`99` prims), `97` FFs, `0` BRAM, `0` DSP** (**`0.41%`** Z7010); full PS7+AXI4-Lite SoC: **`690` Slice LUTs, `768` FFs, `0` BRAM, `0` DSP** (**`3.92%`**) | [standalone_utilization.rpt](results/vivado/standalone_utilization.rpt) · [ps_utilization.rpt](results/vivado/ps_utilization.rpt) |
| **Clean bitstream & DRC** | `Bitgen Completed Successfully` (**0 errors, 0 critical warnings, 0 DRC errors, 0 failed nets**) | [results/vivado_post_impl_summary.json](results/vivado_post_impl_summary.json) |
| **Official Red Pitaya pinout** | Pins verified verbatim from `RedPitaya/RedPitaya-FPGA` `sdc/red_pitaya.xdc` (`G17`, `G18`, `U18/U19`, `F16..J14`) | [constraints/red_pitaya_uart.xdc](constraints/red_pitaya_uart.xdc) |
| **Live hardware proof — internal loopback** | **`ID_REG = 0x55415254`**, **`256 / 256`** passed (`rx_count_hw = 256`, `frame_err = 0`), `115,207.37` baud, mean **`96.81 µs`** (`86.80 µs` wire + `~10.0 µs` poll), **0 resets** | [results/hardware/axi_uart_internal_20260623T004239Z.json](results/hardware/axi_uart_internal_20260623T004239Z.json) · [CSV](results/hardware/axi_uart_internal_20260623T004239Z.csv) |
| **Live hardware — external pin test (open)** | **`0 / 256`** passed (`rx_count_hw = 0`, `frame_err = 0`, `~100.02 ms` timeout, stale `rx_hex = 0xFF`) — open/unbridged `DIO0_N` confirms `PULLUP TRUE` holds idle HIGH cleanly; jumper re-test pending | [results/hardware/axi_uart_external_20260623T004444Z.json](results/hardware/axi_uart_external_20260623T004444Z.json) · [CSV](results/hardware/axi_uart_external_20260623T004444Z.csv) |

For full mathematical derivations, trade-offs, limitations, and reviewer/viva Q&A, see **[docs/DESIGN_AND_DEFENSE.md](docs/DESIGN_AND_DEFENSE.md)**.

---

## Live Hardware Results (`rp-f0a15a.local`, `z10_125`, Kernel `6.12.0-redpitaya`)

Measured via [scripts/rp_uart_mmio_test.py](scripts/rp_uart_mmio_test.py) against `uart_axi_lite` mapped at `0x40000000` (`ID_REG = 0x55415254`, `BAUD_DIV = 1085` → `115,207.37` baud, theoretical `8N1` frame time `86.80 µs`):

| Run | Mode | Passed | `rx_count_hw` | `frame_err` | Latency (`min` / `median` / `mean` / `max`) | Interpretation | Artifacts |
| --- | --- | ---: | ---: | ---: | --- | --- | --- |
| `20260623T004239Z`* | `internal` | **256 / 256** | **256** | **0** | `93.95` / `95.53` / `96.81` / `163.60 µs` | Full AXI4-Lite → TX → RX → IRQ-free poll path verified on silicon | [JSON](results/hardware/axi_uart_internal_20260623T004239Z.json) · [CSV](results/hardware/axi_uart_internal_20260623T004239Z.csv) |
| `20260623T004444Z`* | `external` | **0 / 256** | **0** | **0** | `100,013.87` / `100,018.89` / `100,018.80` / `100,052.22 µs` | `rx_hex` stayed `0xFF` (prior byte; not reset by `soft_rst`) with `0` framing errors across `25.6 s` → `DIO0_P` (`G17`) & `DIO0_N` (`G18`) were **not bridged**; confirms `PULLUP TRUE` idle immunity. Re-run with jumper attached. | [JSON](results/hardware/axi_uart_external_20260623T004444Z.json) · [CSV](results/hardware/axi_uart_external_20260623T004444Z.csv) |

*\*Timestamps reflect the board's offline RTC clock on link-local Ethernet. An earlier failed SSH password-probe log (`Permission denied`) is also retained in [results/hardware/hardware_report_20261231T123045Z.json](results/hardware/hardware_report_20261231T123045Z.json).*

---

## Resource Utilization — Yosys Pre-Impl vs. Vivado 2025.1 Post-Route (`xc7z010clg400-1`)

> *Zynq-7010 (`xc7z010clg400-1`) provides `17,600` Slice LUTs and `35,200` FFs (`80` DSPs, `120` RAMB18 eq.).*

| Design / Tool | LUTs | FFs | `CARRY4` | BRAM | DSP | `WNS` (`125 MHz`) | % of Z7010 LUTs |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `uart_tx` (Yosys 0.33) | 17 | 26 (`25`/`1`) | 4 | 0 | 0 | — | 0.10% |
| `uart_rx` (Yosys 0.33) | 68 | 38 (`36`/`2`) | 12 | 0 | 0 | — | 0.39% |
| `uart_echo` (Yosys 0.33) | 100 | 90 (`87`/`3`) | 16 | 0 | 0 | — | 0.57% |
| **`red_pitaya_uart_top` (Vivado 2025.1 routed)** | **73** *(99 prims)* | **97 (`94`/`3`)** | **0** | **0** | **0** | **`+3.958 ns`** | **0.41%** |
| `uart_axi_lite` (Yosys 0.33, core only) | 240 | 195 (`186`/`9`) | 38 | 0 | 0 | — | 1.36% |
| **`rp_uart_ps_bd_wrapper` (Vivado 2025.1 routed)**\* | **690** *(688 logic + 2 SRL)* | **768 (`718`/`27`/`23`)** | **41** | **0** | **0** | **`+0.310 ns`** | **3.92%** |

*\*Full SoC includes `processing_system7_0`, `axi_smc` SmartConnect, `rst_ps7_0_125M`, and `uart_axi_lite_0`. FF breakdown: `FDRE`/`FDCE`/`FDSE` (`FDRE`/`FDSE` on earlier rows).*

- **Standalone PL routed timing (`adc_clk` `125 MHz`):** `WNS = +3.958 ns`, `TNS = 0.000 ns`, `WHS = +0.160 ns`, `WPWS = +3.500 ns` (`0/244` failing), routing `0.039%` V / `0.039%` H.
- **Full PS7 + AXI4-Lite routed timing (`clk_fpga_0` `125 MHz`):** `WNS = +0.310 ns`, `TNS = 0.000 ns`, `WHS = +0.019 ns`, `WPWS = +3.020 ns` (`0/1,739` failing, critical path `clks_per_bit_reg[1] → cpb_safe (fo=65) → 5× CARRY4 → rx_cnt_reg[4]/CE`).
- **AXI4-Lite simulation (`tb_uart_axi_lite.v`, `-Wall -g2012`):** `ID_REG = 0x55415254` (`"UART"`), default `BAUD_DIV = 1085`, **256 / 256** internal loopback bytes, **4 / 4** external pin loopback bytes, **0 warnings**.
- *Raw artifacts: [results/yosys_xilinx_synth.txt](results/yosys_xilinx_synth.txt) · [results/yosys_axi_lite_synth.txt](results/yosys_axi_lite_synth.txt) · [results/vivado_post_impl_summary.json](results/vivado_post_impl_summary.json) · [results/vivado/](results/vivado/).*

---

## Repository Structure

```text
red-pitaya-fpga-uart/
├── rtl/
│   ├── uart_tx.v                      # Parameterized 8N1 transmitter (LSB-first)
│   ├── uart_rx.v                      # 8N1 receiver (2-FF sync, mid-bit reject, frame err)
│   ├── uart_echo.v                    # Portable echo core + 1-byte buffer + LED readout
│   ├── red_pitaya_uart_top.v          # Standalone PL top (IBUFGDS+BUFG, POR, E1, LEDs)
│   └── uart_axi_lite.v                # Self-contained AXI4-Lite 8N1 UART (base 0x40000000)
├── tb/
│   ├── tb_uart.v                      # Fast CI sanity testbench (14 checks)
│   ├── tb_uart_comprehensive.v        # Exhaustive 256-byte + burst + glitch + drift suite
│   └── tb_uart_axi_lite.v             # AXI4-Lite 256-byte internal + 4-byte external TB
├── constraints/
│   ├── red_pitaya_uart.xdc            # Standalone PL XDC constraints (diff 125 MHz clock)
│   └── red_pitaya_uart_ps.xdc         # Zynq PS7 XDC constraints (E1, LEDs, bitstream compress)
├── scripts/
│   ├── build_vivado_ps.tcl            # Vivado 2025.1 Block Design: PS7 + M_AXI_GP0 + UART
│   ├── build_vivado.tcl               # Standalone PL Vivado batch build (Z7010 / Z7020)
│   ├── bit_to_fpga_bin.py             # Converts .bit -> byte-swapped FPGA Manager .bin
│   ├── rp_uart_mmio_test.py           # On-board /dev/mem 256-byte verifier (internal/external)
│   ├── generate_evidence.py           # Rebuilds CSV, JSON & PNG plots from VCD + stdout
│   ├── deploy_to_rp.ps1               # Windows PowerShell deploy script (standalone PL)
│   ├── deploy_to_rp.sh                # Linux/macOS bash deploy script (standalone PL)
│   └── rp_uart_hardware_check.py      # SSH probe + pyserial echo verifier (USB-UART cable)
├── results/
│   ├── sim_stdout.txt                 # Verbatim Icarus Verilog simulation log
│   ├── verification_summary.json      # Machine-readable test results & sweep arrays
│   ├── baud_accuracy_table.csv        # Baud error across 9600 .. 1,000,000 baud
│   ├── yosys_xilinx_synth.txt         # Verbatim Yosys XC7 report (standalone modules)
│   ├── yosys_axi_lite_synth.txt       # Verbatim Yosys XC7 report (uart_axi_lite)
│   ├── vivado_post_impl_summary.json  # Combined Vivado 2025.1 routed summary JSON
│   ├── uart_waveform_capture.vcd      # Open in GTKWave or re-plot with Python
│   ├── uart_waveforms.png             # Annotated waveform diagram
│   ├── baud_tolerance.png             # Empirical baud-drift pass/fail chart
│   ├── vivado/
│   │   ├── standalone_timing_summary.rpt   # Routed timing (red_pitaya_uart_top, WNS=+3.958 ns)
│   │   ├── standalone_utilization.rpt      # Routed util (73 Slice LUTs, 97 FFs)
│   │   ├── ps_timing_summary.rpt           # Routed timing (PS7+AXI4-Lite SoC, WNS=+0.310 ns)
│   │   └── ps_utilization.rpt              # Routed util (690 Slice LUTs, 768 FFs)
│   └── hardware/
│       ├── axi_uart_internal_20260623T004239Z.json  # Live 256/256 internal loopback summary
│       ├── axi_uart_internal_20260623T004239Z.csv   # Per-byte latency & pass log (256 rows)
│       ├── axi_uart_external_20260623T004444Z.json  # Live open-pin external test (0/256)
│       ├── axi_uart_external_20260623T004444Z.csv   # Per-byte timeout log (256 rows)
│       └── hardware_report_20261231T123045Z.json    # Earlier SSH auth-failure probe log
├── docs/
│   ├── DESIGN_AND_DEFENSE.md          # Full mathematical defense, trade-offs & viva Q&A
│   └── HARDWARE_DEPLOYMENT.md         # PS7 + AXI4-Lite deploy guide for rp-f0a15a.local
└── .github/workflows/ci.yml           # Automated Icarus Verilog CI (incl. AXI4-Lite TB)
```

---

## Quick Start

### 1. Reproduce Simulation & Evidence Plots (Any OS)

```bash
# Standalone comprehensive suite + plots
iverilog -Wall -g2012 -o /tmp/tb_uart_comp \
  rtl/uart_tx.v rtl/uart_rx.v rtl/uart_echo.v tb/tb_uart_comprehensive.v
vvp /tmp/tb_uart_comp | tee results/sim_stdout.txt
python3 scripts/generate_evidence.py

# AXI4-Lite 256-byte internal + 4-byte external testbench
iverilog -Wall -g2012 -o /tmp/tb_uart_axi_lite \
  rtl/uart_axi_lite.v tb/tb_uart_axi_lite.v
vvp /tmp/tb_uart_axi_lite
```

### 2. Build & Verify Zynq PS7 + AXI4-Lite on `rp-f0a15a.local` (Windows PowerShell)

*Use this flow on Red Pitaya OS `6.12.0-redpitaya` (keeps `M_AXI_GP0` alive; standalone PL-only bitstreams cause a Linux/AXI reset).*

```powershell
# Build Vivado Block Design bitstream & convert .bit -> FPGA Manager .bin
& "D:\Xilinx\2025.1\Vivado\bin\vivado.bat" -mode batch -source scripts\build_vivado_ps.tcl
python scripts\bit_to_fpga_bin.py build_ps\rp_uart_ps.bit build_ps\rp_uart_ps.bin

# Upload & load onto rp-f0a15a.local
scp build_ps\rp_uart_ps.bin scripts\rp_uart_mmio_test.py root@rp-f0a15a.local:/root/
ssh root@rp-f0a15a.local 'systemctl stop redpitaya_nginx redpitaya_scpi 2>/dev/null || true; rmdir /configfs/device-tree/overlays/Full 2>/dev/null || true; /opt/redpitaya/bin/fpgautil -b /root/rp_uart_ps.bin; echo STATE=$(cat /sys/class/fpga_manager/fpga0/state); /opt/redpitaya/bin/monitor 0x40000014'

# Internal loopback (zero wires) -> expect 256/256 pass
ssh root@rp-f0a15a.local 'python3 /root/rp_uart_mmio_test.py --mode internal'

# External E1 pin loopback (jumper DIO0_P [G17] <-> DIO0_N [G18]) -> expect 256/256 pass
ssh root@rp-f0a15a.local 'python3 /root/rp_uart_mmio_test.py --mode external'
```

See **[docs/HARDWARE_DEPLOYMENT.md](docs/HARDWARE_DEPLOYMENT.md)** for full `rp-f0a15a.local` OS notes, troubleshooting, and reverting to the factory Red Pitaya FPGA (`overlay.sh v0.94`).
