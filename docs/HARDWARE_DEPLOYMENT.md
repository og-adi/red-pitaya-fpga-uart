# Hardware Deployment Guide — `rp-f0a15a.local`

Step-by-step guide to build, flash, test, and save live hardware verification artifacts for your connected Red Pitaya at **`rp-f0a15a.local`**.

---

## 1. Check Board Model & OS Version

SSH into the board from Windows PowerShell (or Linux/macOS terminal):

```powershell
ssh root@rp-f0a15a.local "echo MODEL=$(/opt/redpitaya/bin/monitor -f); cat /opt/redpitaya/fpga/version.txt 2>/dev/null; uname -r"
```

- `z10` → `xc7z010clg400-1` (default)
- `z20` → `xc7z020clg400-1`

*(Default SSH password on stock Red Pitaya OS is typically `root`.)*

---

## 2. Build Bitstream in Vivado (Windows)

Find `vivado.bat` if it isn't on `PATH`:

```powershell
Get-ChildItem -Path C:\Xilinx, D:\Xilinx, C:\AMDDesignTools -Filter vivado.bat -Recurse -ErrorAction SilentlyContinue | Select-Object -ExpandProperty FullName
```

Then run the turnkey script (auto-detects `vivado.bat`, builds, probes `rp-f0a15a.local`, and uploads):

```powershell
# Zynq-7010 (default):
.\scripts\deploy_to_rp.ps1 -HostName rp-f0a15a.local

# Zynq-7020:
.\scripts\deploy_to_rp.ps1 -HostName rp-f0a15a.local -Part xc7z020clg400-1
```

Or run Vivado directly:

```powershell
& "C:\Xilinx\Vivado\2024.2\bin\vivado.bat" -mode batch -source scripts\build_vivado.tcl
```

Save the generated Vivado reports to commit alongside the simulation evidence:

```powershell
Copy-Item build\timing_summary.rpt results\vivado_timing_summary.rpt
Copy-Item build\utilization.rpt    results\vivado_utilization.rpt
```

---

## 3. Load Bitstream onto `rp-f0a15a.local`

Choose the method matching your Red Pitaya OS version:

### OS 2.07-43 or newer (`overlay.sh`, recommended)

Convert `.bit` to FPGA-Manager `.bit.bin` using Xilinx `bootgen`:

```powershell
"all: { build\red_pitaya_uart_top.bit }" | Set-Content build\rp.bif
bootgen -image build\rp.bif -arch zynq -process_bitstream bin -o build\red_pitaya_uart_top.bit.bin -w
scp build\red_pitaya_uart_top.bit.bin root@rp-f0a15a.local:/root/
```

On the Red Pitaya (`ssh root@rp-f0a15a.local`):

```bash
MODEL=$(/opt/redpitaya/bin/monitor -f)
rw
mkdir -p /opt/redpitaya/fpga/${MODEL}/uart
cp /root/red_pitaya_uart_top.bit.bin /opt/redpitaya/fpga/${MODEL}/uart/fpga.bit.bin
/opt/redpitaya/sbin/overlay.sh v0.94 uart
ro
cat /tmp/loaded_fpga.inf
```

### OS 2.00 – 2.05-37 (`fpgautil`)

```bash
fpgautil -b /root/red_pitaya_uart_top.bit.bin
```

### OS 1.04 or older (`/dev/xdevcfg`)

```bash
cat /root/red_pitaya_uart_top.bit > /dev/xdevcfg
```

---

## 4. Wiring (3.3 V LVCMOS ONLY)

> **WARNING:** Red Pitaya E1 pins are **3.3 V LVCMOS** and are **NOT 5 V tolerant**. Always verify your USB-to-UART adapter is switched to **3.3 V**.

| USB-to-UART Adapter | Red Pitaya E1 Pin | Zynq Pin |
| --- | --- | --- |
| **TX** | `DIO0_N` (`uart_rx_i`) | `G18` |
| **RX** | `DIO0_P` (`uart_tx_o`) | `G17` |
| **GND** | `GND` | Ground |

*(No adapter handy? You can still verify `red_pitaya_uart_top` loads cleanly with `cat /tmp/loaded_fpga.inf` and probe `DIO0_P` idle-high = `3.3 V` with a multimeter.)*

---

## 5. Run & Save Live 256-Byte Hardware Verification

```powershell
python -m pip install pyserial
python scripts\rp_uart_hardware_check.py --host rp-f0a15a.local --serial-port COM5
```

This writes:
- `results/hardware/hardware_report_<timestamp>.json` (SSH board metadata + 256-byte echo stats + latency)
- `results/hardware/hardware_echo_<timestamp>.csv` (every `TX`, `RX`, `pass`, and round-trip latency in ms)

Commit those files back to the repo to attach live hardware proof directly alongside the simulation evidence!

---

## 6. Revert to Factory Red Pitaya FPGA

```bash
# OS 2.07+:
/opt/redpitaya/sbin/overlay.sh v0.94 v0.94
# Or simply reboot the Red Pitaya:
reboot
```
