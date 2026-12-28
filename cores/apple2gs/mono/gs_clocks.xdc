# The machine's three clocks come from one PLL inside layer 2 (rtl/trx/gs_clk.v, fed by the host's 100 MHz cpu_clk): 28.636 MHz, 14.318 MHz and 14.318 MHz half a period later.
# They are one group, timed against each other; against every clock of the host they are asynchronous (each crossing in rtl/trx is a toggle or "two samples agree").
# (The host's cpu_clk group in pins.xdc is made of the clock of mmcm_ddr/CLKOUT2 alone, without the clocks generated from it.)
set_clock_groups -asynchronous -name gs_machine -group [get_clocks -of_objects [get_pins -hier -filter {NAME =~ *gs_pll/CLKOUT0 || NAME =~ *gs_pll/CLKOUT1 || NAME =~ *gs_pll/CLKOUT2}]]
