# Design Justification & Engineering Defense

This document states **every technical claim** made for the Red Pitaya `8N1` FPGA UART, derives the **mathematical proof or empirical evidence** behind each decision, discloses **known limitations**, and answers **expected design-review / viva questions**.

---

## 1. Architecture Overview

```text
  adc_clk_i[1:0] (125 MHz diff, U18/U19)
         │
     [IBUFGDS] → [BUFG] → clk (125 MHz) ──→ [11-bit POR (~8.2 µs)] → rst
         │
         ▼
  ┌─────────────────────────────────────────────────────────────────────┐
  │                        uart_echo (portable)                         │
  │                                                                     │
  │  uart_rx_i (G18, DIO0_N, PULLUP)                                    │
  │      │                                                              │
  │   [2-FF CDC Sync] → [uart_rx FSM] ─┬─→ rx_data[7:0] → led_o[7:0]   │
  │                      mid-bit start │                  (F16..J14)    │
  │                      stop check    └─→ [1-byte pending buf]         │
  │                                              │                      │
  │                                        [uart_tx FSM]                │
  │                                              │                      │
  │                                              ▼                      │
  │                                  uart_tx_o (G17, DIO0_P, LVCMOS33)  │
  └─────────────────────────────────────────────────────────────────────┘
```

Separating vendor-free `uart_echo.v` from Xilinx-specific `red_pitaya_uart_top.v` guarantees that the **exact same RTL** simulates cleanly under open-source Icarus Verilog, synthesizes under Yosys `synth_xilinx`, and implements cleanly in Vivado without black-boxing vendor primitives.

---

## 2. Claim-by-Claim Technical Defense

### Claim 1 — Integer Clock Divider Achieves `+0.00640%` Baud Error at `115,200` baud
- **Formula:**
  $$\text{CLKS\_PER\_BIT} = \left\lfloor \frac{f_{\text{clk}} + B/2}{B} \right\rfloor = \left\lfloor \frac{125{,}000{,}000 + 57{,}600}{115{,}200} \right\rfloor = 1{,}085$$
- **Actual baud rate:** $125{,}000{,}000 / 1{,}085 = 115{,}207.37\text{ baud}$
- **Relative error:** $(115{,}207.37 - 115{,}200) / 115{,}200 = +0.00640\%$ (more than **300× tighter** than the common `±2%` RS-232/UART spec!).
- **Why not a fractional baud generator (DDS/accumulator)?** A fractional accumulator would reduce `+0.00640%` to `~0%` at the cost of extra adder/register area and **±1 clock-cycle jitter** per bit (`±8 ns`). Because `125 MHz` divides cleanly across every standard baud rate from `9,600` to `1,000,000` (worst case `-0.269%` at `921,600` baud — see [results/baud_accuracy_table.csv](../results/baud_accuracy_table.csv)), integer division is **simpler, jitter-free, and strictly smaller**.

### Claim 2 — Receiver Tolerates Worst-Case Asynchronous Clock Drift (`±5.26%` Theoretical)
- Sampling starts at the **falling edge** of `START` and jumps `HALF_BIT = 542` cycles to the center of `START`, then steps by `CLKS_PER_BIT = 1,085` cycles for `D0..D7` and `STOP`.
- The latest sample in an `8N1` frame is the center of `STOP` (nominally $9.5\ T_{\text{bit}}$ after the `START` falling edge). To sample inside the `STOP` bit window $[9\ T_{\text{bit}}, 10\ T_{\text{bit}}]$:
  $$|\Delta f / f| < \frac{0.5}{9.5} \approx 5.26\%$$
- Accounting for `2-FF` synchronizer uncertainty (`±1` clock = `±0.092%` at `115,200` baud) and transition slew, practical margin is **>`±4.5%`**.
- **Empirical test ([results/sim_stdout.txt](../results/sim_stdout.txt)):** Swept transmitter drift from `-6.0%` to `+6.0%` in `0.5%` steps on alternating worst-case pattern `0xA5`:
  - **`-5.5%` to `+6.0%`**: **PASS** (`0xA5` recovered cleanly).
  - **`-6.0%`**: **FAIL** (`0x25` = `0b0010_0101`, MSB bit 7 drifted across into the next slot!).
  - *Why did `+6.0%` still pass on `0xA5`?* Because `0xA5 = 0b1010_0101` has MSB `bit 7 = 1`, which shares polarity with the `STOP = 1` bit! If tested with `0x25` (`bit 7 = 0`), `+6.0%` would drop `STOP` and raise `rx_frame_err_o`. Documenting this edge case prevents over-claiming beyond `±5.26%`.

### Claim 3 — 2-FF CDC Synchronizer Protects Against Metastability
- `uart_rx_i` arrives from an **external asynchronous clock domain**. Sampling it directly inside the `125 MHz` FSM risks metastability propagating into `state`, `clk_cnt`, or `shift_reg`.
- Two back-to-back flip-flops (`rx_sync1`, `rx_sync2`) reset to `1'b1` (idle polarity, avoiding false start triggers immediately after reset) provide a full `8.0 ns` resolution window (`T_clk = 1/125 MHz`).
- On Xilinx 28 nm 7-series silicon (`Zynq-7010/7020`), a single extra `FDRE` stage reduces metastability probability by $e^{T_{\text{res}}/\tau}$ — pushing **MTBF to many orders of magnitude beyond hardware lifetime** at `115,200` baud (~`115k` transitions/s max).
- **Area cost:** exactly **2 flip-flops**.

### Claim 4 — Mid-Bit Start Verification Rejects Noise Glitches
- After `rx_sync2` goes LOW in `S_IDLE`, `uart_rx` counts `HALF_BIT - 1` clocks and **re-samples `rx_sync2`**.
- Any LOW glitch strictly shorter than `HALF_BIT` (`< 4.34 µs` at `115,200` baud) returns the FSM straight to `S_IDLE` without asserting `rx_valid_o` or `rx_frame_err_o`.
- **Empirical test:** Every pulse width `g = 1, 2, ..., 9` clocks (`HALF_BIT = 10` in the fast test domain) was rejected (`9/9`).

### Claim 5 — Framing-Error Detection & Self-Recovery
- In `S_STOP`, `rx_sync2` is sampled at the stop-bit center:
  - If `1'b1`: latches `shift_reg` → `rx_data_o` and pulses `rx_valid_o` for 1 clock.
  - If `1'b0`: suppresses `rx_valid_o`, pulses `rx_frame_err_o` for 1 clock, and returns cleanly to `S_IDLE`.
- **Empirical test:** Following a forced `STOP = 0` error, the very next valid byte (`0x5A`) was received, latched onto `led_o`, and echoed back with zero residual corruption.

### Claim 6 — 1-Byte Pending Buffer Handles Zero-Gap Back-to-Back Traffic
- Because `uart_rx` releases to `S_IDLE` at the **center of `STOP`**, it can receive the next byte while `uart_tx` is still finishing the second half of the previous byte's `STOP` bit.
- Without buffering, that byte would be dropped whenever `tx_busy_o == 1`.
- The 1-byte pending register (`pending_valid`, `pending_data`) holds the arriving byte and launches `uart_tx` on the exact cycle `tx_busy_o` drops.
- **Empirical test:** `4/4` back-to-back zero-gap bytes (`0x11, 0x22, 0x33, 0x44`) echoed cleanly.
- **Honest limit:** If a sustained mismatch exists where RX baud is **faster** than TX baud across *hundreds* of continuous bytes with zero idle gap, a 1-byte buffer eventually overflows; the upgrade path is a parameterized synchronous FIFO (16–64 bytes in LUTRAM/BRAM).

### Claim 7 — Synchronous Active-High Reset & Internal Power-On Reset (POR)
- Xilinx 7-series `FDRE`/`FDSE` flip-flops have native **synchronous reset** inputs. Active-high synchronous reset avoids asynchronous recovery/removal timing hazards and packs cleanly without extra reset-tree LUTs.
- `red_pitaya_uart_top` includes an 11-bit POR counter (`por_cnt[10]` goes HIGH after `1,024` cycles ≈ `8.2 µs @ 125 MHz`), guaranteeing clean initialization with **no external reset button required**.

### Claim 8 — Verified Pinout & Electrical Safety
- Every pin in [constraints/red_pitaya_uart.xdc](../constraints/red_pitaya_uart.xdc) matches official `RedPitaya/RedPitaya-FPGA` `sdc/red_pitaya.xdc`:
  - `adc_clk_i[1:0]` (`U18`/`U19`, `DIFF_HSTL_I_18`, `125 MHz`)
  - `uart_tx_o` → `DIO0_P` (`G17`, `LVCMOS33`, `FAST`, `8 mA`)
  - `uart_rx_i` → `DIO0_N` (`G18`, `LVCMOS33`, `PULLUP TRUE` — prevents floating/spurious `START` bits when unplugged!)
  - `led_o[0..7]` → `F16, F17, G15, H15, K14, G14, J15, J14` (`LVCMOS33`, `SLOW`, `4 mA`)

### Claim 9 — Minimal Footprint & Verified Post-Route Timing Margin (Vivado 2025.1)
- **Pre-implementation (Yosys `0.33 synth_xilinx -family xc7`):** `uart_echo` used `100` LUTs, `90` FFs, `16 CARRY4`, `0` BRAM, `0` DSP.
- **Post-route standalone PL (`red_pitaya_uart_top`, [standalone_utilization.rpt](../results/vivado/standalone_utilization.rpt)):** **`73` Slice LUTs** (`0.41%` of Zynq-7010; packed from `99` LUT primitives via LUT combining: `LUT1=1, LUT2=8, LUT3=14, LUT4=22, LUT5=24, LUT6=30`), **`97` FFs** (`94 FDRE + 3 FDSE`, `0.28%`), **`27` Slices**, **`0 CARRY4`**, **`0` BRAM**, **`0` DSP**, `0` DRC errors, `0` failed nets, and `0.039%` routing utilization.
- **Timing closure (`adc_clk` `125 MHz` / `8.000 ns`, [standalone_timing_summary.rpt](../results/vivado/standalone_timing_summary.rpt)):**
  - **Setup:** **`WNS = +3.958 ns`**, `TNS = 0.000 ns`, `0 / 244` failing → implied minimum period `4.042 ns` (**`Fmax ≈ 247.4 MHz`**, nearly **2×** target!).
  - **Hold / Pulse width:** **`WHS = +0.160 ns`**, `THS = 0.000 ns`, **`WPWS = +3.500 ns`**, `TPWS = 0.000 ns` (`0 / 98` failing).
  - **Cross-tool agreement:** Yosys predicted `100` LUTs vs. Vivado's `99` LUT primitives (**1 LUT difference!**).

### Claim 10 — Zynq PS7 + AXI4-Lite Wrapper Keeps `M_AXI_GP0` Alive on Red Pitaya OS `6.12.0`
- **Empirical hardware finding (`rp-f0a15a.local`, `z10_125`, kernel `6.12.0-redpitaya`):** Flashing the pure standalone PL bitstream (`red_pitaya_uart_top.bit.bin`, which omits `processing_system7_0`) caused an immediate board reset/reboot (`Connection reset`, `uptime` dropped to `7 min`) both via `/sys/class/fpga_manager/fpga0/firmware` and via `/opt/redpitaya/bin/fpgautil -b`. Inspection of `ps -ef` and `/opt/redpitaya/fpga/z10_125/v0.94/fpga.dtso` confirmed the active `Full` overlay binds kernel IRQ handlers (`irq/57-osc`, `irq/58-osc_ch1`, `irq/59-osc_ch2`) and `xadc_wiz@83c00000` over `M_AXI_GP0`.
- **Architecture fix:** [rtl/uart_axi_lite.v](../rtl/uart_axi_lite.v) wraps a runtime-configurable `8N1` TX/RX core (`2-FF` sync, mid-bit start reject, framing error, LED readout) in an AXI4-Lite slave mapped at **`0x40000000`** (`64K` window) via [scripts/build_vivado_ps.tcl](../scripts/build_vivado_ps.tcl) (`processing_system7_0`, `M_AXI_GP0`, `FCLK_CLK0 = 125 MHz`).
- **Register map (`0x40000000`, 32-bit aligned):**
  - `0x00 TX_DATA` (W): `[7:0]` byte to transmit (triggers `tx_start`)
  - `0x04 RX_DATA` (R): `[7:0]` last received byte (clears `rx_valid_sticky` unless a new frame arrives simultaneously)
  - `0x08 STATUS` (R): `[0]` `tx_busy`, `[1]` `rx_valid_sticky`, `[2]` `rx_frame_err_sticky`, `[3]` `tx_done_sticky`, `[4]` `internal_loopback_en`, `[31:16]` `rx_byte_count`
  - `0x0C CONTROL` (RW): `[0]` `soft_rst`, `[1]` `internal_loopback_en`, `[2]` `clear_flags`
  - `0x10 BAUD_DIV` (RW): clocks per bit (default `1085` → `115,207.37` baud at `125 MHz`)
  - `0x14 ID_REG` (R): constant `0x55415254` (`"UART"`)
- **Verification (simulation, Yosys & Vivado 2025.1 routed SoC):**
  - `tb/tb_uart_axi_lite.v` (`iverilog -Wall -g2012`, **0 warnings**): `ID_REG = 0x55415254`, default `BAUD_DIV = 1085`, **`256/256`** internal loopback bytes (`rx_count=256`), **`4/4`** external pin loopback bytes (`rx_count=4`).
  - Yosys `0.33 synth_xilinx -top uart_axi_lite -family xc7` ([results/yosys_axi_lite_synth.txt](../results/yosys_axi_lite_synth.txt)): **`240` LUTs** (`1.36%` of Zynq-7010), **`195` FFs** (`186 FDRE + 9 FDSE`), **`38 CARRY4`**, **`0` BRAM**, **`0` DSP**, `0` problems.
  - **Vivado 2025.1 routed full SoC (`rp_uart_ps_bd_wrapper`, incl. `processing_system7_0`, `axi_smc` SmartConnect, `rst_ps7_0_125M`, `uart_axi_lite_0`):**
    - Utilization ([ps_utilization.rpt](../results/vivado/ps_utilization.rpt)): **`690` Slice LUTs** (`3.92%`: `688` logic + `2` SRL16E), **`768` FFs** (`2.18%`: `718 FDRE + 27 FDCE + 23 FDSE`), **`41 CARRY4`**, **`0` BRAM**, **`0` DSP**.
    - Timing ([ps_timing_summary.rpt](../results/vivado/ps_timing_summary.rpt), `clk_fpga_0` `125 MHz`): **`WNS = +0.310 ns`** (`0 / 1,739` failing, `Fmax ≈ 130.0 MHz`), **`WHS = +0.019 ns`**, **`WPWS = +3.020 ns`** (`0 / 771` failing) — **all constraints MET**.
    - *Critical-path insight:* Worst setup path is `clks_per_bit_reg[1]/C → cpb_safe (fanout 65) → 5× CARRY4 → rx_cnt_reg[4]/CE` (`7.120 ns` data path, `10` logic levels: `37.5%` logic / `62.5%` route). Because `REG_BAUDDIV` writes are already guarded by `>= 16'd2`, registering `cpb_safe` (or removing the combinational clamp) would recover substantial slack toward `~200+ MHz`.
  - Hardware verification script [scripts/rp_uart_mmio_test.py](../scripts/rp_uart_mmio_test.py) runs directly on the Red Pitaya via `/dev/mem` (requiring **no USB-UART cable** for `--mode internal`, or a single jumper wire `DIO0_P ↔ DIO0_N` for `--mode external`).
- **Live hardware results (`rp-f0a15a.local`, `z10_125`, kernel `6.12.0-redpitaya`):**
  - **Internal loopback** ([JSON](../results/hardware/axi_uart_internal_20260623T004239Z.json) · [CSV](../results/hardware/axi_uart_internal_20260623T004239Z.csv)): `ID_REG = 0x55415254` (`"UART"`), `BAUD_DIV = 1085` → **`115,207.37` baud**, **`256 / 256` bytes passed** (`0x00..0xFF`), **`rx_count_hw = 256`**, **`frame_err = 0`**, **0 resets/crashes**.
  - **Physics timing sanity check:** Theoretical `8N1` 10-bit frame time at `115,207.37` baud is `86.80 µs`; measured AXI `TX_DATA` write → `STATUS.rx_valid` poll latency is `min = 93.95 µs`, `median = 95.53 µs`, **`mean = 96.81 µs`** (`~10.0 µs` Linux `/dev/mem` polling overhead), `max = 163.60 µs`.
  - **External pin test** ([JSON](../results/hardware/axi_uart_external_20260623T004444Z.json) · [CSV](../results/hardware/axi_uart_external_20260623T004444Z.csv)): **`0 / 256` passed**, **`rx_count_hw = 0`**, **`frame_err = 0`**, every row timed out at `100.01..100.05 ms` with stale `rx_hex = 0xFF` (from the preceding internal run — `soft_rst` clears flags and counters, not `rx_latched`). Consistent with `DIO0_P` (`G17`) and `DIO0_N` (`G18`) not being physically bridged, empirically confirming `PULLUP TRUE` keeps `uart_rx_i` idle HIGH with zero false triggers across `25.6 s`. *(Board RTC reported `20260623T004239Z` / `20260623T004444Z` on offline link-local Ethernet.)*

---

## 3. Known Limitations & Planned Extensions

| Limitation | Impact | Planned Upgrade |
| --- | --- | --- |
| No parity bit (`8N1` only) | Cannot detect single-bit flips if line noise occurs | Add `PARITY` parameter (`NONE`/`EVEN`/`ODD`) |
| 1-byte pending buffer (no deep FIFO) | Cannot buffer long bursts if external TX runs faster than local TX | Add parameterized sync ring-buffer FIFO |
| Standalone PL image resets `6.12.0-redpitaya` | Pure PL-only bitstream lacks `processing_system7_0` / `M_AXI_GP0` responder | **Resolved & verified on live hardware** via `uart_axi_lite.v` + `scripts/build_vivado_ps.tcl` (`256/256` internal pass on `rp-f0a15a.local`) |
| External pin loopback capture is unbridged (`0/256`) | `axi_uart_external_20260623T004444Z` shows `0` frames & `0` errors (open `DIO0_N`) | Re-run `--mode external` with a verified jumper between `DIO0_P` (`G17`) and `DIO0_N` (`G18`) on E1 |
| Combinational `cpb_safe` clamp limits PS7 slack | `WNS = +0.310 ns` (meets `125 MHz`, `Fmax ≈ 130.0 MHz`) | Register `cpb_safe` (or clamp solely on `REG_BAUDDIV` write) to recover slack |
| Single-bit mid-bit sampling (not 16× majority vote) | Less noise averaging on analog-noisy lines than 3-sample majority | Add 16× oversampling tick + 2-of-3 majority filter |

---

## 4. Reviewer / Viva Q&A

1. **Q: Why didn't you use `clk_fpga_0` from the Zynq PS instead of `adc_clk_i`?**
   *A:* `adc_clk_i` (`125 MHz` low-jitter differential crystal/clock synthesizer) works completely standalone without instantiating or configuring the Zynq Processing System block diagram in Vivado, keeping the project minimal and portable across OS versions. If you later add an AXI-Lite PS interface, you can switch to `FCLK_CLK0`.
2. **Q: What happens if a cable disconnects from `uart_rx_i`?**
   *A:* `PULLUP TRUE` on `G18` holds `uart_rx_i` cleanly HIGH (idle), preventing floating noise from firing spurious `START` bits or corrupting `led_o`.
3. **Q: Why isn't `tx_start_i` gated with `~tx_busy_o` inside `uart_tx`?**
   *A:* `uart_tx` ignores `tx_start_i` outside `S_IDLE` by design, protecting an active frame from mid-transmission corruption while keeping the interface simple.
4. **Q: Could `uart_rx` miss a `START` bit right after `STOP` if TX is slightly faster?**
   *A:* `uart_rx` samples `STOP` at its center (`0.5 T_bit` early) and immediately re-enters `S_IDLE`, giving a full half-bit guard band to catch the next falling edge even under maximum clock drift.
5. **Q: Why does `results/sim_stdout.txt` show `0x25` when drift is `-6.0%`?**
   *A:* With a `6%` slower transmitter, each bit is `6.38%` longer (`9.234 µs` vs `8.681 µs`). By bit 7 (`8.5` nominal bit times after `START`), cumulative drift exceeds half a bit period, so the receiver samples **bit 6 (`0`)** instead of **bit 7 (`1`)**, turning `0xA5` (`1010_0101`) into `0x25` (`0010_0101`).
6. **Q: How do you prove this doesn't consume Red Pitaya's analog DSP budget?**
   *A:* It uses **0 BRAM, 0 DSP48E1 slices, and < 0.6% of Zynq-7010 LUTs**, leaving > 99% of the FPGA free for custom signal processing.
