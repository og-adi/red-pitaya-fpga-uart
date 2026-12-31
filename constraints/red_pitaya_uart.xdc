# =============================================================================
# Red Pitaya STEMlab 125-14 XDC Constraints for Standalone 8N1 UART Echo
# Package pins verified against official RedPitaya/RedPitaya-FPGA sdc/red_pitaya.xdc
# =============================================================================

# 125 MHz differential ADC clock (8.000 ns period)
set_property IOSTANDARD DIFF_HSTL_I_18 [get_ports {adc_clk_i[*]}]
set_property PACKAGE_PIN U18           [get_ports {adc_clk_i[1]}]
set_property PACKAGE_PIN U19           [get_ports {adc_clk_i[0]}]
create_clock -period 8.000 -name adc_clk [get_ports {adc_clk_i[1]}]

# Extension connector E1 (3.3 V LVCMOS)
# DIO0_P = G17 (UART TX output)
# DIO0_N = G18 (UART RX input)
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
