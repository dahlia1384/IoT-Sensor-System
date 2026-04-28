#include "sensor_manager.h"
#include "../drivers/adc.h"
#include <string.h>

static sensor_t sensors[ADC_CHANNELS];

static const sensor_config_t default_configs[ADC_CHANNELS] = {
    { "temperature_0",  100, 3000 },
    { "temperature_1",  100, 3000 },
    { "humidity_0",     200, 3100 },
    { "humidity_1",     200, 3100 },
    { "pressure_0",     500, 2800 },
    { "light_0",          0, 3300 },
    { "voltage_rail",  3000, 3300 },
    { "battery",       1500, 3300 },
};

void sensor_manager_init(void) {
    for (uint8_t i = 0; i < ADC_CHANNELS; i++) {
        sensors[i].config = default_configs[i];
        sensors[i].valid  = false;
        sensors[i].alarm  = false;
    }
}

void sensor_manager_update(void) {
    adc_sample_t samples[ADC_CHANNELS];
    if (adc_read_all(samples) != ADC_OK)
        return;

    for (uint8_t i = 0; i < ADC_CHANNELS; i++) {
        sensors[i].reading = samples[i];
        sensors[i].valid   = true;
        int32_t mv = samples[i].millivolts;
        sensors[i].alarm = (mv < sensors[i].config.lo_alarm_mv ||
                            mv > sensors[i].config.hi_alarm_mv);
    }
}

sensor_t *sensor_get(uint8_t idx) {
    return (idx < ADC_CHANNELS) ? &sensors[idx] : NULL;
}

bool sensor_any_alarm(void) {
    for (uint8_t i = 0; i < ADC_CHANNELS; i++) {
        if (sensors[i].valid && sensors[i].alarm)
            return true;
    }
    return false;
}
