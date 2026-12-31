# =============================================================================
# Vivado build script for Red Pitaya standalone 8N1 UART echo design.
# Usage (Windows PowerShell / cmd):
#   vivado -mode batch -source fpga/uart/scripts/build_vivado.tcl
# Optional Zynq-7020 target:
#   vivado -mode batch -source fpga/uart/scripts/build_vivado.tcl -tclargs xc7z020clg400-1
# =============================================================================

set script_dir [file dirname [file normalize [info script]]]
set uart_root  [file normalize [file join $script_dir ..]]
set build_dir  [file join $uart_root build]
set top_module red_pitaya_uart_top

if {$argc > 0} {
    set part_name [lindex $argv 0]
} else {
    set part_name xc7z010clg400-1
}

file mkdir $build_dir
puts "Building $top_module for part $part_name in $build_dir"

create_project -force rp_uart $build_dir -part $part_name

add_files [list \
    [file join $uart_root rtl uart_tx.v] \
    [file join $uart_root rtl uart_rx.v] \
    [file join $uart_root rtl uart_echo.v] \
    [file join $uart_root rtl red_pitaya_uart_top.v] \
]
add_files -fileset constrs_1 [file join $uart_root constraints red_pitaya_uart.xdc]

set_property top $top_module [current_fileset]
update_compile_order -fileset sources_1

# Run synthesis, implementation, reports, and bitstream generation
launch_runs synth_1 -jobs 4
wait_on_run synth_1

launch_runs impl_1 -to_step write_bitstream -jobs 4
wait_on_run impl_1

open_run impl_1
report_timing_summary -file [file join $build_dir timing_summary.rpt]
report_utilization    -file [file join $build_dir utilization.rpt]

set bit_src [file join $build_dir rp_uart.runs impl_1 "${top_module}.bit"]
set bit_dst [file join $build_dir "${top_module}.bit"]
file copy -force $bit_src $bit_dst

# Also write a raw .bin copy (note: OS 2.00+ fpgautil prefers bootgen-wrapped .bit.bin;
# see fpga/uart/README.md for exact loading commands).
write_cfgmem -force -format bin -interface smapx32 -disablebitswap \
    -loadbit "up 0x0 $bit_dst" [file join $build_dir "${top_module}.bin"]

puts "Done! Bitstream saved to: $bit_dst"
