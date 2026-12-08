//Copyright (C)2014-2026 GOWIN Semiconductor Corporation.
//All rights reserved.
//File Title: Timing Constraints file
//Tool Version: V1.9.9.03  Education (64-bit)
//Created Time: 2026-12-07 15:12:15
create_clock -name clk -period 37.037 -waveform {0 18.518} [get_ports {clk}]
# Gowin derives the PLL output clock from clk and the rPLL configuration.
# Only the first stages of the UART-to-PSP synchronizers are asynchronous.
set_false_path -from [get_clocks {clk}] -to [get_regs {gen_enable_meta* timing_update_meta* psp_reset_sync*}]

# The UART timing bytes are held stable while the toggle crosses two stages.
# Bound their data paths so they settle before the delayed update is consumed.
set_max_delay -from [get_clocks {clk}] -to [get_regs {psp_pulse_ticks* psp_delay_ticks* psp_length* psp_published_banks* psp_custom_enable* psp_first_bytes*}] 10
# Capture is qualified by the synchronized toggle, not by adjacent clock edges.
set_false_path -hold -from [get_clocks {clk}] -to [get_regs {psp_pulse_ticks* psp_delay_ticks* psp_length* psp_published_banks* psp_custom_enable* psp_first_bytes*}]
set_false_path -to [get_regs {active_banks_meta*}]
set_max_delay -from [get_clocks {clk}] -to [get_regs {psp_sync_delay_ticks* psp_sync_width_ticks*}] 10
set_false_path -hold -from [get_clocks {clk}] -to [get_regs {psp_sync_delay_ticks* psp_sync_width_ticks*}]
