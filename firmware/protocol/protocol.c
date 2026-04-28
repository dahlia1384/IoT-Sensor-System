#include "protocol.h"
#include "../hal/hal.h"
#include "../core/sensor_manager.h"
#include "../drivers/adc.h"
#include <inttypes.h>
#include <stdio.h>
#include <string.h>

#define BUF_SIZE  1024

static char buf[BUF_SIZE];

void proto_init(void) {
    hal_uart_init(PROTO_BAUD);
}

void proto_send_readings(uint32_t seq) {
    int pos = 0;
    pos += snprintf(buf + pos, BUF_SIZE - pos,
                    "{\"seq\":%" PRIu32 ",\"sensors\":[", seq);

    for (uint8_t i = 0; i < ADC_CHANNELS && pos < BUF_SIZE - 64; i++) {
        sensor_t *s = sensor_get(i);
        if (!s || !s->valid)
            continue;

        pos += snprintf(buf + pos, BUF_SIZE - pos,
                        "%s{\"ch\":%u,\"name\":\"%s\","
                        "\"raw\":%u,\"mv\":%" PRId32
                        ",\"ts\":%" PRIu32 ",\"alarm\":%s}",
                        i == 0 ? "" : ",",
                        (unsigned)i,
                        s->config.name,
                        (unsigned)s->reading.raw,
                        s->reading.millivolts,
                        s->reading.timestamp_ms,
                        s->alarm ? "true" : "false");
    }

    pos += snprintf(buf + pos, BUF_SIZE - pos, "]}\n");
    hal_uart_write((const uint8_t *)buf, (uint16_t)pos);
}
