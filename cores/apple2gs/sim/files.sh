# the source list of the core, in compile order (sourced by the benches; core_sources.tcl has the same list). $R = cores/apple2gs/rtl
GS_SRC="$R/src/65C816/P65C816_pkg.sv $R/src/65C816/BCDAdder.v $R/src/65C816/adder4.v $R/src/65C816/bit_adder.v $R/src/65C816/AddSubBCD.sv $R/src/65C816/ALU.sv $R/iigs/AddrGen.sv
$R/iigs/mcode.sv $R/iigs/P65C816.sv $R/src/mmu.sv $R/src/zipgs_regs.sv $R/src/video_timing.v $R/src/soundglu.v $R/src/es5503.v $R/src/paddle_timer.v $R/iigs/iwm_flux.v $R/iigs/flux_drive.v
$R/src/scc_iigs_wrapper.v $R/src/scc8530.v $R/src/uart/rxuart.v $R/src/uart/txuart.v $R/src/vgc.v $R/iigs/iigs.sv $R/iigs/adb.v $R/iigs/prtc.v $R/iigs/hdd.v $R/iigs/iwm_woz.v $R/iigs/sound.v $R/iigs/clock_divider.v
$R/trx/gs_rams.v $R/trx/gs_slowram.v $R/trx/gs_lpf.v $R/trx/gs_stubs.v $R/trx/gs_mem.v $R/trx/gs_ddr.v $R/trx/gs_aux.v $R/trx/gs_trk.v $R/trx/gs_hdd.v $R/trx/gs_kbd.v $R/trx/gs_pixw.v $R/trx/gs_regs.v $R/trx/gs_clk.v $R/trx/gs_top.v"
