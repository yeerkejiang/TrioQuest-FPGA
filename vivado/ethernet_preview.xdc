# Nexys A7-100T Master XDC, onboard LAN8720A RMII transmitter.
set_property -dict {PACKAGE_PIN D5 IOSTANDARD LVCMOS33} [get_ports ETH_REFCLK]
set_property -dict {PACKAGE_PIN B3 IOSTANDARD LVCMOS33} [get_ports ETH_RSTN]
set_property -dict {PACKAGE_PIN B9 IOSTANDARD LVCMOS33} [get_ports ETH_TXEN]
set_property -dict {PACKAGE_PIN A10 IOSTANDARD LVCMOS33} [get_ports {ETH_TXD[0]}]
set_property -dict {PACKAGE_PIN A8 IOSTANDARD LVCMOS33} [get_ports {ETH_TXD[1]}]

set_property IOB TRUE [get_ports {ETH_TXD[*] ETH_TXEN}]

create_generated_clock -name rmii_ref -source [get_pins ethernet_clock/forward_clock/C] -divide_by 1 [get_ports ETH_REFCLK]
set_output_delay -clock rmii_ref -max 4.000 [get_ports {ETH_TXD[*] ETH_TXEN}]
set_output_delay -clock rmii_ref -min -2.000 [get_ports {ETH_TXD[*] ETH_TXEN}]

# Payload and row metadata are stable while the synchronized request is pending.
# The acknowledge path prevents writes to the same mailbox while it is read.
set_clock_groups -asynchronous \
    -group [get_clocks -of_objects [get_pins board_clock/pixel_buffer/O]] \
    -group [get_clocks -of_objects [get_pins ethernet_clock/ethernet_buffer/O]]

# MDIO is sampled and driven on opposite phases of the divided management clock.
set_property -dict {PACKAGE_PIN C9 IOSTANDARD LVCMOS33} [get_ports ETH_MDC]
set_property -dict {PACKAGE_PIN A9 IOSTANDARD LVCMOS33 PULLTYPE PULLUP} [get_ports ETH_MDIO]

# USB-UART TX from the computer. The receiver synchronizes this input.
set_property -dict {PACKAGE_PIN C4 IOSTANDARD LVCMOS33 PULLTYPE PULLUP} [get_ports UART_TXD_IN]
set_false_path -from [get_ports UART_TXD_IN] -to [get_pins {pc_keyboard/rx_sync_reg[0]/D}]
