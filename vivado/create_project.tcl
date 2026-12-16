set root [file normalize [file join [file dirname [info script]] ..]]
set rtl [file join $root rtl]
set sim [file join $root sim]
set project_dir [file join $root project]
set xpr [file join $project_dir trio_quest.xpr]
if {[file exists $xpr]} {
    open_project $xpr
} else {
    create_project trio_quest $project_dir -part xc7a100tcsg324-1
}
set_property target_language Verilog [current_project]

set design_files {pixel_clock_reset.v ps2_rx.v player_input.v vga_timing.v player_move.v level_map.v
                  game_hazard_track.v game_rules.v game_draw.v game_core.v seven_seg.v pwm_audio.v
                  game_top.v game_draw_assets.vh}
proc add_missing {fileset paths} {
    foreach path $paths {
        if {[llength [get_files -quiet -of_objects [get_filesets $fileset] $path]] == 0} {
            add_files -norecurse -fileset $fileset $path
        }
    }
}
set design_paths {}
foreach name $design_files {
    lappend design_paths [file join $rtl $name]
}
add_missing sources_1 $design_paths
set_property include_dirs [list $rtl] [get_filesets sources_1]
set_property file_type {Verilog Header} [get_files [file join $rtl game_draw_assets.vh]]
set_property top game_top [get_filesets sources_1]
add_missing constrs_1 [list [file join $root vivado game.xdc]]

set test_paths [glob -directory $sim tb_*.v]
set analog_rtl [file join $rtl adkeyboard.v]
add_missing sim_1 [linsert $test_paths 0 $analog_rtl]
set_property include_dirs [list $rtl] [get_filesets sim_1]
set_property top tb_vga_timing [get_filesets sim_1]
set_property xsim.simulate.runtime 0ns [get_filesets sim_1]
update_compile_order -fileset sources_1
update_compile_order -fileset sim_1
puts "TRIOQUEST_PROJECT: $xpr"

