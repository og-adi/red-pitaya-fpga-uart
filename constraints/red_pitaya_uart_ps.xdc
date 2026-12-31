# =============================================================================
# Red Pitaya STEMlab 125-14 XDC Constraints for Zynq PS7 + AXI4-Lite UART
# Clock (FCLK_CLK0 = 125 MHz) and DDR/MIO come from processing_system7_0.
# Package pins verified against official RedPitaya/RedPitaya-FPGA sdc/red_pitaya.xdc
# =============================================================================

# Extension connector E1 (3.3 V LVCMOS)
# DIO0_P = G17 (UART TX output)
# DIO0_N = G18 (UART RX input, internal pull-up prevents floating start bits)
set_property -dict {PACKAGE_PIN G17 IOSTANDARD LVCMOS33 SLEW FAST DRIVE 8} [get_ports uart_tx_o]
set_property -dict {PACKAGE_PIN G18 IOSTANDARD LVCMOS33 PULLUP TRUE}       [get_ports uart_rx_i]

# On-board LEDs [7:0] display the last received 8-bit UART byte
set_property IOSTANDARD LVCMOS33 [get_ports {led_o[*]}]
set_property SLEW       SLOW     [get_ports {led_o[*]}]
set_property DRIVE      4        [get_ports {led_o[*]}]
set_property PACKAGE_PIN F16     [get_ports {led_o[0]}]
set_property PACKAGE_PIN F17     [get_ports {led_o[1]}]
set_property PACKAGE_PIN G15     [get_ports {led_o[2]}]
set_property PACKAGE_PIN H15     [get_ports {led_o[3]}]
set_property PACKAGE_PIN K14     [get_ports {led_o[4]}]
set_property PACKAGE_PIN G14     [get_ports {led_o[5]}]
set_property PACKAGE_PIN J15     [get_ports {led_o[6]}]
set_property PACKAGE_PIN J14     [get_ports {led_o[7]}]

# Compress bitstream (~1 MB instead of ~2.1 MB, matching Red Pitaya factory fpga.bin)
set_property BITSTREAM.GENERAL.COMPRESS TRUE [current_design]
