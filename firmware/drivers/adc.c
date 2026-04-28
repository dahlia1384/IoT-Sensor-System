#include "adc.h"
#include "hal.h"
#include <stddef.h>

#define ADC_TIMEOUT_MS  10
#define ADC_SETTLE_US   10

/* Maps logical channel to hardware MUX select bits */
static const uint8_t channel_map[ADC_CHANNELS] = {
    0x00, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07
};

adc_status_t adc_init(void) {
    hal_adc_clock_enable();
    hal_adc_set_resolution(ADC_RESOLUTION_BITS);
    hal_adc_set_vref(ADC_VREF_MV);
    hal_adc_enable();

    /* Self-calibration on startup */
    hal_adc_calibrate();
    hal_delay_ms(2);
    return ADC_OK;
}

adc_status_t adc_read(uint8_t channel, adc_sample_t *out) {
    if (channel >= ADC_CHANNELS || out == NULL)
        return ADC_ERR_INVALID_CHANNEL;

    hal_adc_select_channel(channel_map[channel]);
    hal_delay_us(ADC_SETTLE_US);
    hal_adc_start_conversion();

    uint32_t deadline = hal_get_tick_ms() + ADC_TIMEOUT_MS;
    while (!hal_adc_conversion_done()) {
        if (hal_get_tick_ms() > deadline)
            return ADC_ERR_TIMEOUT;
    }

    out->channel      = channel;
    out->raw          = hal_adc_read_result();
    out->millivolts   = adc_raw_to_mv(out->raw);
    out->timestamp_ms = hal_get_tick_ms();
    return ADC_OK;
}

adc_status_t adc_read_all(adc_sample_t samples[ADC_CHANNELS]) {
    for (uint8_t ch = 0; ch < ADC_CHANNELS; ch++) {
        adc_status_t s = adc_read(ch, &samples[ch]);
        if (s != ADC_OK)
            return s;
    }
    return ADC_OK;
}

int32_t adc_raw_to_mv(uint16_t raw) {
    return ((int32_t)raw * ADC_VREF_MV) / ADC_MAX_VALUE;
}
