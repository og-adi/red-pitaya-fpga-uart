# Hardware Deployment Guide — `rp-f0a15a.local` (`z10_125`, Kernel `6.12.0-redpitaya`)

Verified board facts from `rp-f0a15a.local`:
- **Model:** `z10_125` (`xc7z010clg400-1`)
- **Kernel:** `6.12.0-redpitaya`
- **FPGA loader:** `/opt/redpitaya/bin/fpgautil` (factory image at `/opt/redpitaya/fpga/z10_125/v0.94/fpga.bin`)
- **Active factory overlays:** `Full` (`osc@05000000`, `osc_ch1@01000000`, `osc_ch2@02000000`, `xadc_wiz@83c00000`) and `Led`
- **Important finding:** A pure standalone PL bitstream (no `processing_system7_0`) causes an immediate Linux/AXI reset when loaded over `v0.94`. **Use the Zynq PS7 + AXI4-Lite UART build (`scripts/build_vivado_ps.tcl`) below** so `M_AXI_GP0` stays alive cleanly under Red Pitaya OS `6.12.0-redpitaya`!
- **Note on `overlay.sh`:** The shipped `overlay.sh` on this OS sets `CUSTOMFPGA=/opt/$1/fpga.bin` (ignoring `$2`), so use `/opt/redpitaya/bin/fpgautil -b ...` directly for custom bitstreams, and `overlay.sh v0.94` to revert to factory.

---

## 1. Build the Zynq PS7 + AXI4-Lite Bitstream (Windows PowerShell)

```powershell
git pull origin main
& "D:\Xilinx\2025.1\Vivado\bin\vivado.bat" -mode batch -source scripts\build_vivado_ps.tcl
```

Convert `.bit` → FPGA Manager `.bin` (strips header & byte-swaps 32-bit words to match factory `fpga.bin`):

```powershell
python scripts\bit_to_fpga_bin.py build_ps\rp_uart_ps.bit build_ps\rp_uart_ps.bin
```

---

## 2. Upload & Load onto `rp-f0a15a.local`

```powershell
scp build_ps\rp_uart_ps.bin root@rp-f0a15a.local:/root/
scp scripts\rp_uart_mmio_test.py root@rp-f0a15a.local:/root/

# Safely unload factory Full overlay (removes osc/xadc drivers) and flash rp_uart_ps.bin
ssh root@rp-f0a15a.local 'systemctl stop redpitaya_nginx redpitaya_scpi 2>/dev/null || true; rmdir /configfs/device-tree/overlays/Full 2>/dev/null || true; /opt/redpitaya/bin/fpgautil -b /root/rp_uart_ps.bin; echo EXIT=$?; echo STATE=$(cat /sys/class/fpga_manager/fpga0/state); /opt/redpitaya/bin/monitor 0x40000014'
```

Expected output:
- `EXIT=0`
- `STATE=operating`
- **`0x55415254`** (ASCII `"UART"` from `ID_REG` at `0x40000014`!)

---

## 3. Run Live 256-Byte Hardware Verification (No USB-UART Cable Needed!)

### Test A — Internal loopback (zero wires)
```powershell
ssh root@rp-f0a15a.local 'python3 /root/rp_uart_mmio_test.py --mode internal'
```

### Test B — Physical E1 pin loopback (single jumper wire `DIO0_P` ↔ `DIO0_N`)
Connect one jumper wire between **`DIO0_P` (`G17`, TX)** and **`DIO0_N` (`G18`, RX)** on extension header **E1** (3.3 V LVCMOS):
```powershell
ssh root@rp-f0a15a.local 'python3 /root/rp_uart_mmio_test.py --mode external'
```

Copy the saved hardware proof back into this repo:
```powershell
mkdir -p results\hardware
scp root@rp-f0a15a.local:/root/uart_hw_results/* results\hardware\
```

---

## 4. Revert to Factory Red Pitaya FPGA Anytime

```powershell
ssh root@rp-f0a15a.local '/opt/redpitaya/sbin/overlay.sh v0.94 && systemctl start redpitaya_nginx'
```
*(Or simply reboot the Red Pitaya.)*
