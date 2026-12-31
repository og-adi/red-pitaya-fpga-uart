# =============================================================================
# Vivado 2025.1 Block Design build script: Zynq PS7 + AXI4-Lite 8N1 UART
# Coexists cleanly with Red Pitaya OS 6.12.0 (keeps M_AXI_GP0 alive!) and maps
# uart_axi_lite at physical address 0x40000000 (ID_REG 0x40000014 = 0x55415254).
#
# Usage (Windows PowerShell):
#   & "D:\Xilinx\2025.1\Vivado\bin\vivado.bat" -mode batch -source scripts\build_vivado_ps.tcl
# Optional Zynq-7020:
#   & "D:\Xilinx\2025.1\Vivado\bin\vivado.bat" -mode batch -source scripts\build_vivado_ps.tcl -tclargs xc7z020clg400-1
# =============================================================================

set script_dir [file dirname [file normalize [info script]]]
set uart_root  [file normalize [file join $script_dir ..]]
set build_dir  [file join $uart_root build_ps]
set bd_name    rp_uart_ps_bd

if {$argc > 0} {
    set part_name [lindex $argv 0]
} else {
    set part_name xc7z010clg400-1
}

file mkdir $build_dir
puts "Building Zynq PS7 + AXI4-Lite UART for $part_name in $build_dir"

create_project -force rp_uart_ps $build_dir -part $part_name

# Add RTL module so it can be referenced directly in the Block Design
add_files [file join $uart_root rtl uart_axi_lite.v]
add_files -fileset constrs_1 [file join $uart_root constraints red_pitaya_uart_ps.xdc]
update_compile_order -fileset sources_1

# Create Block Design
create_bd_design $bd_name

# Instantiate Zynq-7000 PS7 (keeps M_AXI_GP0 + FCLK_CLK0=125 MHz active for Linux)
set ps7 [create_bd_cell -type ip -vlnv xilinx.com:ip:processing_system7:5.5 processing_system7_0]
apply_bd_automation -rule xilinx.com:bd_rule:processing_system7 \
    -config {make_external "FIXED_IO, DDR" Master "Disable" Slave "Disable"} $ps7

set_property -dict [list \
    CONFIG.PCW_USE_M_AXI_GP0 {1} \
    CONFIG.PCW_EN_CLK0_PORT {1} \
    CONFIG.PCW_FPGA0_PERIPHERAL_FREQMHZ {125} \
    CONFIG.PCW_EN_RST0_PORT {1} \
] $ps7

# Add our AXI4-Lite UART RTL module as a block design reference
set uart_ip [create_bd_cell -type module -reference uart_axi_lite uart_axi_lite_0]

# Auto-connect AXI4-Lite master M_AXI_GP0 -> uart_axi_lite_0/s_axi (+ SmartConnect & proc_sys_reset)
apply_bd_automation -rule xilinx.com:bd_rule:axi4 \
    -config [list \
        Clk_master {Auto} \
        Clk_slave  {Auto} \
        Clk_xbar   {Auto} \
        Master     {/processing_system7_0/M_AXI_GP0} \
        Slave      {/uart_axi_lite_0/s_axi} \
        ddr_seg    {Auto} \
        intc_ip    {New AXI SmartConnect} \
        master_apm {0} \
    ] [get_bd_intf_pins uart_axi_lite_0/s_axi]

# Pin uart_axi_lite_0 cleanly to Red Pitaya's standard PL base address 0x40000000
set mapped_seg [get_bd_addr_segs -quiet processing_system7_0/Data/SEG_uart_axi_lite_0*]
if {[llength $mapped_seg] > 0} {
    set_property offset 0x40000000 [lindex $mapped_seg 0]
    set_property range  64K        [lindex $mapped_seg 0]
} else {
    assign_bd_address -target_address_space /processing_system7_0/Data \
        [get_bd_addr_segs uart_axi_lite_0/s_axi/reg0] -offset 0x40000000 -range 64K
}

# Expose physical UART pins and LEDs to top-level wrapper
make_bd_pins_external [get_bd_pins uart_axi_lite_0/uart_rx_i]
make_bd_pins_external [get_bd_pins uart_axi_lite_0/uart_tx_o]
make_bd_pins_external [get_bd_pins uart_axi_lite_0/led_o]
set_property name uart_rx_i [get_bd_ports uart_rx_i_0]
set_property name uart_tx_o [get_bd_ports uart_tx_o_0]
set_property name led_o     [get_bd_ports led_o_0]

validate_bd_design
save_bd_design

# Generate HDL wrapper and set as top
make_wrapper -files [get_files ${bd_name}.bd] -top
add_files -norecurse [file join $build_dir rp_uart_ps.gen sources_1 bd $bd_name hdl "${bd_name}_wrapper.v"]
set_property top "${bd_name}_wrapper" [current_fileset]
update_compile_order -fileset sources_1

# Run synthesis, implementation, reports, and compressed bitstream generation
launch_runs synth_1 -jobs 4
wait_on_run synth_1
if {[get_property PROGRESS [get_runs synth_1]] ne "100%"} {
    error "synth_1 failed: [get_property STATUS [get_runs synth_1]]"
}

launch_runs impl_1 -to_step write_bitstream -jobs 4
wait_on_run impl_1
if {[get_property PROGRESS [get_runs impl_1]] ne "100%"} {
    error "impl_1 failed: [get_property STATUS [get_runs impl_1]]"
}

open_run impl_1
report_timing_summary -file [file join $build_dir timing_summary.rpt]
report_utilization    -file [file join $build_dir utilization.rpt]

set bit_src [file join $build_dir rp_uart_ps.runs impl_1 "${bd_name}_wrapper.bit"]
set bit_dst [file join $build_dir "rp_uart_ps.bit"]
file copy -force $bit_src $bit_dst

puts "Done! Bitstream saved to: $bit_dst"
