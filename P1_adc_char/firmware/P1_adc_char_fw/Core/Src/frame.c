/**
 * @file    frame.c
 * @brief   Binary frame encoder. See frame.h for the wire format.
 */
#include "frame.h"
#include "crc16.h"
#include "usb_io.h"
#include <string.h>

static uint8_t frame_buf[FRAME_HEADER_SIZE + FRAME_MAX_PAYLOAD + FRAME_CRC_SIZE];

int frame_send(uint8_t type, uint16_t seq, const uint8_t *payload, uint16_t len)
{
    if (len > FRAME_MAX_PAYLOAD)
    {
        return -3;
    }
    frame_buf[0] = FRAME_SYNC0;
    frame_buf[1] = FRAME_SYNC1;
    frame_buf[2] = type;
    frame_buf[3] = (uint8_t)(seq & 0xFFu);
    frame_buf[4] = (uint8_t)(seq >> 8);
    frame_buf[5] = (uint8_t)(len & 0xFFu);
    frame_buf[6] = (uint8_t)(len >> 8);
    if (len > 0u)
    {
        memcpy(&frame_buf[FRAME_HEADER_SIZE], payload, len);
    }
    uint16_t crc = crc16_ccitt(&frame_buf[2], (size_t)(FRAME_HEADER_SIZE - 2u + len));
    frame_buf[FRAME_HEADER_SIZE + len]      = (uint8_t)(crc & 0xFFu);
    frame_buf[FRAME_HEADER_SIZE + len + 1u] = (uint8_t)(crc >> 8);

    return usb_io_write(frame_buf, (uint32_t)(FRAME_HEADER_SIZE + len + FRAME_CRC_SIZE));
}
