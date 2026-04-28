#ifndef SENSOR_MANAGER_H
#define SENSOR_MANAGER_H

#include <stdint.h>
#include <stdbool.h>
#include "../drivers/adc.h"

#define SENSOR_NAME_LEN  16

typedef struct {
    char    name[SENSOR_NAME_LEN];
    int32_t lo_alarm_mv;
    int32_t hi_alarm_mv;
} sensor_config_t;

typedef struct {
    sensor_config_t config;
    adc_sample_t    reading;
    bool            valid;
    bool            alarm;
} sensor_t;

void      sensor_manager_init(void);
void      sensor_manager_update(void);
sensor_t *sensor_get(uint8_t idx);
bool      sensor_any_alarm(void);

#endif
