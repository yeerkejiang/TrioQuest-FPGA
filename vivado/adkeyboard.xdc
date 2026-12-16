# Nexys A7-100T JXADC pins 4 and 10, calibration switch/button and six LEDs.
# Digilent's master XDC specifies the 3.3 V bank standard for this pad pair.
set_property -dict {PACKAGE_PIN B18 IOSTANDARD LVCMOS33} [get_ports AD11P]
set_property -dict {PACKAGE_PIN A18 IOSTANDARD LVCMOS33} [get_ports AD11N]
set_property -dict {PACKAGE_PIN V10 IOSTANDARD LVCMOS33} [get_ports SW15]
set_property -dict {PACKAGE_PIN N17 IOSTANDARD LVCMOS33} [get_ports BTNC]
set_property -dict {PACKAGE_PIN H17 IOSTANDARD LVCMOS33} [get_ports {LED[0]}]
set_property -dict {PACKAGE_PIN K15 IOSTANDARD LVCMOS33} [get_ports {LED[1]}]
set_property -dict {PACKAGE_PIN J13 IOSTANDARD LVCMOS33} [get_ports {LED[2]}]
set_property -dict {PACKAGE_PIN N14 IOSTANDARD LVCMOS33} [get_ports {LED[3]}]
set_property -dict {PACKAGE_PIN R18 IOSTANDARD LVCMOS33} [get_ports {LED[4]}]
set_property -dict {PACKAGE_PIN V17 IOSTANDARD LVCMOS33} [get_ports {LED[5]}]
set_false_path -from [get_ports SW15] -to [get_pins analog_pad/calibrate_meta_reg/D]
set_false_path -from [get_ports BTNC] -to [get_pins analog_pad/capture_meta_reg/D]
