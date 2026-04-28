# Timing constraints for sensor_interface on a 50 MHz board (e.g. Digilent Arty A7)

# Primary clock — 50 MHz on pin E3 (adjust pin for your board)
create_clock -period 20.000 -name clk_50 [get_ports clk]

# SPI clock is generated internally; treat as a derived clock
create_generated_clock -name spi_clk_gen \
    -source [get_ports clk] \
    -divide_by 50 \
    [get_pins u_adc/spi_clk_reg/Q]

# Relax SPI I/O timing to ±10 ns (MCP3208 max SPI is 3.6 MHz @ 5 V, 1.8 MHz @ 2.7 V)
set_input_delay  -clock spi_clk_gen -max  8.0 [get_ports adc_miso]
set_input_delay  -clock spi_clk_gen -min  1.0 [get_ports adc_miso]
set_output_delay -clock spi_clk_gen -max  8.0 [get_ports {adc_cs_n adc_sclk adc_mosi}]
set_output_delay -clock spi_clk_gen -min -2.0 [get_ports {adc_cs_n adc_sclk adc_mosi}]

# UART TX is slow — false path from timing perspective
set_output_delay -clock clk_50 -max 20.0 [get_ports uart_tx]

# LEDs are purely async outputs — no timing requirement
set_false_path -to [get_ports {led_alarm[*] led_activity}]

# Reset is asynchronous
set_false_path -from [get_ports rst_n]
