/* Mock HAL for host-native builds and simulation */
#include "hal.h"
#include <stdio.h>
#define _USE_MATH_DEFINES
#include <math.h>

#ifndef M_PI
#  define M_PI 3.14159265358979323846
#endif

#ifdef _WIN32
#  include <windows.h>
static uint32_t now_ms(void) { return (uint32_t)GetTickCount(); }
static void     sleep_ms(uint32_t ms) { Sleep(ms); }
static void     sleep_us(uint32_t us) { (void)us; Sleep(1); }
#else
#  include <unistd.h>
#  include <time.h>
static uint32_t now_ms(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (uint32_t)(ts.tv_sec * 1000 + ts.tv_nsec / 1000000);
}
static void sleep_ms(uint32_t ms)  { usleep(ms  * 1000); }
static void sleep_us(uint32_t us)  { usleep(us); }
#endif

static uint8_t  s_mux          = 0;
static bool     s_conv_ready   = false;
static uint16_t s_conv_result  = 0;

void hal_system_init(void) {}
void hal_wdt_kick(void)    {}

void hal_adc_clock_enable(void)              {}
void hal_adc_set_resolution(uint8_t bits)    { (void)bits; }
void hal_adc_set_vref(uint16_t vref_mv)      { (void)vref_mv; }
void hal_adc_enable(void)                    {}
void hal_adc_calibrate(void)                 {}

void hal_adc_select_channel(uint8_t mux_bits) {
    s_mux       = mux_bits & 0x07;
    s_conv_ready = false;
}

void hal_adc_start_conversion(void) {
    double t = (double)now_ms() / 1000.0;
    double v;
    switch (s_mux) {
        case 0: v = 0.50 + 0.40 * sin(2.0 * M_PI * 0.10 * t); break;
        case 1: v = 0.30 + 0.20 * sin(2.0 * M_PI * 0.30 * t); break;
        case 2: v = fmod(t * 0.05, 1.0);                        break;
        case 3: v = 0.70 + 0.05 * sin(2.0 * M_PI * 1.00 * t); break;
        case 4: v = 0.20 + 0.15 * (sin(t) > 0 ? 1.0 : 0.0);   break;
        case 5: v = 0.50;                                        break;
        case 6: v = 0.10 + 0.80 * fabs(sin(2.0 * M_PI * 0.05 * t)); break;
        case 7: v = 0.90 - fmod(t * 0.02, 0.80);                break;
        default: v = 0.50;
    }
    if (v < 0.0) v = 0.0;
    if (v > 1.0) v = 1.0;
    s_conv_result = (uint16_t)(v * 4095.0);
    s_conv_ready  = true;
}

bool     hal_adc_conversion_done(void) { return s_conv_ready; }
uint16_t hal_adc_read_result(void)     { s_conv_ready = false; return s_conv_result; }

uint32_t hal_get_tick_ms(void)         { return now_ms(); }
void     hal_delay_ms(uint32_t ms)     { sleep_ms(ms); }
void     hal_delay_us(uint32_t us)     { sleep_us(us); }

void hal_uart_init(uint32_t baud)      { (void)baud; }

void hal_uart_write(const uint8_t *buf, uint16_t len) {
    fwrite(buf, 1, len, stdout);
    fflush(stdout);
}
