# The core alone, out of context (about 10 minutes): size and timing before the long build. From host/ of the build tree:
#   docker run --rm --init --user "$(id -u):$(id -g)" -e HOME=/tmp -v ~/trx-apple2gs-0310:/w -w /w/host vivado-env:2024.1 vivado -mode batch -nojournal -nolog -source ../cores/apple2gs/synth_check.tcl
set gs_out ../apple2gs-synth-out
file mkdir $gs_out
create_project -in_memory -part xc7a50tfgg484-1
source ../cores/apple2gs/core_sources.tcl
gs_read
synth_design -mode out_of_context -top gs_top -part xc7a50tfgg484-1
create_clock -name cpu -period 10.000 [get_ports cpu_clk]
create_clock -name ui -period 13.333 [get_ports ui_clk]
create_clock -name sys -period 30.5 [get_ports sys_clk]
create_clock -name mclk -period 81.38 [get_ports mclk]
set_clock_groups -asynchronous -group cpu -group ui -group sys -group mclk -group [get_clocks -of_objects [get_pins -hier -filter {NAME =~ *gs_pll/CLKOUT0 || NAME =~ *gs_pll/CLKOUT1 || NAME =~ *gs_pll/CLKOUT2}]]
opt_design
report_utilization -hierarchical -hierarchical_depth 4 -file $gs_out/util.rpt
report_timing_summary -max_paths 20 -file $gs_out/timing.rpt
puts "=== [lindex [split [report_utilization -return_string] \n] 0]"
foreach l [split [report_utilization -return_string] \n] { if {[regexp {Slice LUTs|Slice Registers|Block RAM Tile|DSPs|LUT as Memory} $l]} { puts "=== $l" } }
foreach k [get_clocks] { set p [get_timing_paths -quiet -group $k -max_paths 1]; if {[llength $p]} { puts "=== clock $k (period [get_property PERIOD $k] ns): WNS [get_property SLACK $p] ns" } }
foreach p [get_timing_paths -max_paths 5] { puts "=== path [get_property SLACK $p] [get_property STARTPOINT_PIN $p] -> [get_property ENDPOINT_PIN $p] ([get_property LOGIC_LEVELS $p] levels)" }
# the biggest blocks: name, LUTs, flip-flops
set rows {}
foreach l [split [report_utilization -hierarchical -hierarchical_depth 3 -return_string] \n] {
  set f [split $l |]; if {[llength $f] < 8 || ![string is integer -strict [string trim [lindex $f 3]]]} { continue }
  lappend rows [list [string trim [lindex $f 3]] [string trim [lindex $f 1]] [string trim [lindex $f 7]]]
}
foreach r [lrange [lsort -integer -decreasing -index 0 $rows] 0 27] { puts "=== block [lindex $r 1]: [lindex $r 0] LUT, [lindex $r 2] FF" }
puts "=== done"
