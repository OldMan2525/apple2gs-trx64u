# gs_top alone through Vivado's synthesis into a functional netlist (scripts/netsim.sh). From host/ of the build tree, NET = output folder
set net $::env(NET)
set gs_out $net
create_project -in_memory -part xc7a50tfgg484-1
source ../cores/apple2gs/core_sources.tcl
gs_read
remove_files [get_files -quiet *gs_clk.v]
read_verilog $net/gs_clk_bb.v
synth_design -mode out_of_context -top gs_top -part xc7a50tfgg484-1
write_verilog -force -mode funcsim $net/net.v
puts "=== netlist written"
