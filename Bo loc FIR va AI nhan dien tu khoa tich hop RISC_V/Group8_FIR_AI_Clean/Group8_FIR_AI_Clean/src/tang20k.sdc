create_clock -name sys_clk -period 37.037 [get_ports {sys_clk}]
# Asynchronous external inputs; synchronizers are in tang20k_top.
set_false_path -from [get_ports {reset_n key_s2 i2s_sd}]

# i2s_sd is synchronized by the two-flop synchronizer inside i2s_rx.
