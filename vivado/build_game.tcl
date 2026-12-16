# TRIO QUEST V5.1 — Vivado batch build script (Nexys A7-100T / xc7a100tcsg324-1).
# Run from the repository root:
#   vivado -mode batch -source vivado/build_game.tcl
#   vivado -mode batch -source vivado/build_game.tcl -tclargs ethernet_preview
#   vivado -mode batch -source vivado/build_game.tcl -tclargs vga_adkeyboard
#   vivado -mode batch -source vivado/build_game.tcl -tclargs kbd_test_top

set script_dir [file normalize [file dirname [info script]]]
set rtl_dir [file join $script_dir .. rtl]
set part xc7a100tcsg324-1
set top game_top
if {[llength $argv] > 1} {
    error "Usage: build_game.tcl ?game_top|kbd_test_top|ethernet_preview|ethernet_preview_adkeyboard|vga_adkeyboard?"
}
if {[llength $argv] == 1} {
    set top [lindex $argv 0]
}

set variant $top
set vga_adkeyboard [expr {$variant eq "vga_adkeyboard"}]
set ethernet_preview [expr {$variant in {ethernet_preview ethernet_preview_adkeyboard}}]
set adkeyboard [expr {$vga_adkeyboard || $variant eq "ethernet_preview_adkeyboard"}]
if {$ethernet_preview || $vga_adkeyboard} {
    set top game_top
}

set rtl_files {pixel_clock_reset.v ps2_rx.v player_input.v}
switch -- $top {
    game_top {
        set xdc_name game.xdc
        lappend rtl_files vga_timing.v player_move.v level_map.v game_hazard_track.v game_rules.v game_draw.v game_core.v seven_seg.v pwm_audio.v game_top.v
    }
    kbd_test_top {
        set xdc_name kbd_test.xdc
        lappend rtl_files kbd_test_top.v
    }
    default {
        error "Unknown top $top. Expected game_top or kbd_test_top."
    }
}

if {$ethernet_preview} {
    lappend rtl_files game_eth_clock.v game_phy_status.v vga_udp_tx.v pc_keyboard_uart.v
}
if {$adkeyboard} {
    lappend rtl_files adkeyboard.v
}

set sources {}
foreach source $rtl_files {
    lappend sources [file normalize [file join $rtl_dir $source]]
}
set release_root [file join $script_dir .. build]
set out_dir [file join $release_root $variant]
file mkdir $out_dir

create_project -in_memory -part $part
set defines {}
if {$ethernet_preview} {
    lappend defines GAME_ETH_PREVIEW
}
if {$adkeyboard} {
    lappend defines GAME_ADKEYBOARD
}
if {$vga_adkeyboard} {
    lappend defines GAME_VGA_KEYBOARD_DEBUG
}
if {[llength $defines]} {
    set_property verilog_define $defines [current_fileset]
}
set_property include_dirs [list $rtl_dir] [current_fileset]
read_verilog $sources
read_xdc [file join $script_dir $xdc_name]
if {$ethernet_preview} {
    read_xdc [file join $script_dir ethernet_preview.xdc]
}
if {$adkeyboard} {
    read_xdc [file join $script_dir adkeyboard.xdc]
}
synth_design -top $top -part $part
if {$vga_adkeyboard} {
    # Expose the last decoded board USB HOST byte over JTAG for on-board checks.
    create_debug_core kbd_ila ila
    set_property C_DATA_DEPTH 1024 [get_debug_cores kbd_ila]
    set keyboard_clock [get_nets -of_objects [get_pins board_clock/pixel_buffer/O]]
    connect_debug_port kbd_ila/clk $keyboard_clock
    set scan_nets {}
    for {set bit 0} {$bit < 8} {incr bit} {
        lappend scan_nets [get_nets [format {byte_data[%d]} $bit]]
    }
    lappend scan_nets [get_nets byte_valid]
    lappend scan_nets [get_nets byte_error]
    set_property PORT_WIDTH [llength $scan_nets] [get_debug_ports kbd_ila/probe0]
    connect_debug_port kbd_ila/probe0 $scan_nets
    if {[llength [get_ports -quiet {UART_TXD_IN ETH_*}]]} {
        error "The standalone VGA build must not include network or PC serial ports"
    }
}
opt_design
place_design
route_design
if {$ethernet_preview} {
    set worst_setup [get_timing_paths -quiet -delay_type max -max_paths 1]
    if {[llength $worst_setup] && ([get_property SLACK $worst_setup] < 0.0)} {
        phys_opt_design -directive AggressiveExplore
    }
}

# 布线结束后输出派生时钟、建立时间和保持时间、资源以及规则检查结果。
report_clocks -file [file join $out_dir clocks.rpt]
report_timing_summary -delay_type min_max -report_unconstrained -file [file join $out_dir timing_summary.rpt]
report_utilization -file [file join $out_dir utilization.rpt]
report_drc -file [file join $out_dir drc.rpt]
report_methodology -file [file join $out_dir methodology.rpt]
if {$top eq "game_top"} {
    report_cdc -details -file [file join $out_dir cdc.rpt]
    report_io -file [file join $out_dir io.rpt]
    set packing [open [file join $out_dir ologic.rpt] w]
    foreach port [get_ports -quiet {VGA_R[*] VGA_G[*] VGA_B[*] VGA_HS VGA_VS ETH_TXD[*] ETH_TXEN}] {
        set driver [get_cells -quiet -of_objects [all_fanin -flat -startpoints_only -to $port] -filter {IS_SEQUENTIAL}]
        set site [get_sites -quiet -of_objects $driver]
        puts $packing "$port $driver $site"
    }
    close $packing
}
if {$vga_adkeyboard} {
    write_debug_probes -force [file join $out_dir $variant.ltx]
}
write_bitstream -force [file join $out_dir $variant.bit]
