#ifndef HAL_H
#define HAL_H

#include <stdint.h>
#include <stdbool.h>

/* ADC peripheral */
void     hal_adc_clock_enable(void);
void     hal_adc_set_resolution(uint8_t bits);
void     hal_adc_set_vref(uint16_t vref_mv);
void     hal_adc_enable(void);
void     hal_adc_calibrate(void);
void     hal_adc_select_channel(uint8_t mux_bits);
void     hal_adc_start_conversion(void);
bool     hal_adc_conversion_done(void);
uint16_t hal_adc_read_result(void);

/* Timer / delay */
uint32_t hal_get_tick_ms(void);
void     hal_delay_ms(uint32_t ms);
void     hal_delay_us(uint32_t us);

/* UART */
void     hal_uart_init(uint32_t baud);
void     hal_uart_write(const uint8_t *buf, uint16_t len);

/* System */
void     hal_system_init(void);
void     hal_wdt_kick(void);

#endif
