#ifndef PROTOCOL_H
#define PROTOCOL_H

#include <stdint.h>

#define PROTO_BAUD  115200

void proto_init(void);
void proto_send_readings(uint32_t seq);

#endif
