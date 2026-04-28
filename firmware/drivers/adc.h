#ifndef ADC_H
#define ADC_H

#include <stdint.h>

#define ADC_CHANNELS        8
#define ADC_RESOLUTION_BITS 12
#define ADC_VREF_MV         3300
#define ADC_MAX_VALUE       ((1 << ADC_RESOLUTION_BITS) - 1)

typedef struct {
    uint8_t  channel;
    uint16_t raw;
    int32_t  millivolts;
    uint32_t timestamp_ms;
} adc_sample_t;

typedef enum {
    ADC_OK = 0,
    ADC_ERR_TIMEOUT,
    ADC_ERR_INVALID_CHANNEL,
    ADC_ERR_NOT_READY,
} adc_status_t;

adc_status_t adc_init(void);
adc_status_t adc_read(uint8_t channel, adc_sample_t *out);
adc_status_t adc_read_all(adc_sample_t samples[ADC_CHANNELS]);
int32_t      adc_raw_to_mv(uint16_t raw);

#endif
