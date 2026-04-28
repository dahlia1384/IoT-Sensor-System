#include "sensor_manager.h"
#include "../drivers/adc.h"
#include "../hal/hal.h"
#include "../protocol/protocol.h"

#define SAMPLE_INTERVAL_MS  500

int main(void) {
    hal_system_init();
    adc_init();
    sensor_manager_init();
    proto_init();

    uint32_t seq       = 0;
    uint32_t next_tick = hal_get_tick_ms();

    while (1) {
        hal_wdt_kick();

        if (hal_get_tick_ms() >= next_tick) {
            sensor_manager_update();
            proto_send_readings(seq++);
            next_tick += SAMPLE_INTERVAL_MS;
        }
    }

    return 0;
}
