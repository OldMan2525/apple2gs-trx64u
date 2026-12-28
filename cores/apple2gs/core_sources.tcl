# The Apple IIgs core's source list (top: rtl/trx/gs_top.v). Sourced from host/ (Vivado's working directory) by mono/build_mono.tcl and synth_check.tcl; the caller sets gs_out, a
# folder that exists. No Apple ROM is read: rtl/rom holds the slot 7 hard disk firmware (upstream's own, source hdd.a65), the default battery RAM and a free character set (rtl/NOTICE).
if {![info exists gs]} { set gs ../cores/apple2gs }
set gs_c $gs/rtl/src/65C816
# compile order: the package first (sim/files.sh has the same list for the benches)
set gs_list [list \
  $gs_c/P65C816_pkg.sv $gs_c/BCDAdder.v $gs_c/adder4.v $gs_c/bit_adder.v $gs_c/AddSubBCD.sv $gs_c/ALU.sv $gs/rtl/iigs/AddrGen.sv $gs/rtl/iigs/mcode.sv $gs/rtl/iigs/P65C816.sv \
  $gs/rtl/src/mmu.sv $gs/rtl/src/zipgs_regs.sv $gs/rtl/src/video_timing.v $gs/rtl/src/soundglu.v $gs/rtl/src/es5503.v $gs/rtl/src/paddle_timer.v $gs/rtl/iigs/iwm_flux.v \
  $gs/rtl/iigs/flux_drive.v $gs/rtl/src/scc_iigs_wrapper.v $gs/rtl/src/scc8530.v $gs/rtl/src/uart/rxuart.v $gs/rtl/src/uart/txuart.v $gs/rtl/src/vgc.v \
  $gs/rtl/iigs/iigs.sv $gs/rtl/iigs/adb.v $gs/rtl/iigs/prtc.v $gs/rtl/iigs/hdd.v $gs/rtl/iigs/iwm_woz.v $gs/rtl/iigs/sound.v $gs/rtl/iigs/clock_divider.v]
foreach f {gs_rams gs_slowram gs_lpf gs_stubs gs_mem gs_ddr gs_aux gs_trk gs_hdd gs_kbd gs_pixw gs_regs gs_clk gs_top} { lappend gs_list $gs/rtl/trx/$f.v }
# Vivado gets copies: the memory images' names become absolute paths (each must be found as often as the table says), Quartus' ramstyle attributes go
file mkdir $gs_out/gs
foreach f [list $gs/rtl/src/dhr_lut.vh $gs/rtl/trx/gs_kbd_tab.vh] { file copy -force $f $gs_out/gs/ }
set gs_img [dict create prtc.v {rtl/roms/pram_init.hex pram_init.hex} hdd.v {rtl/roms/hdd.hex hdd.hex} vgc.v {chr.mem chr_kegs.mem}]
set gs_rn {}
foreach f $gs_list {
  set fh [open $f]; set t [read $fh]; close $fh
  set tail [file tail $f]
  if {[dict exists $gs_img $tail]} {
    lassign [dict get $gs_img $tail] from to
    set abs [file normalize $gs/rtl/rom/$to]
    if {![file isfile $abs]} { error "core_sources: no $abs" }
    if {[regsub -all "\"$from\"" $t "\"$abs\"" t] < 1} { error "core_sources: $tail does not name $from" }
  }
  regsub -all {\(\*\s*ramstyle[^*]*\*\)} $t {} t
  set o $gs_out/gs/$tail
  set fh [open $o w]; puts -nonewline $fh $t; close $fh
  lappend gs_rn $o
}
proc gs_read {} { global gs_rn; read_verilog -sv $gs_rn }
