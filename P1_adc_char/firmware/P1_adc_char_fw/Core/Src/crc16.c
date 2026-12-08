/**
 * @file    crc16.c
 * @brief   Table-driven CRC-16/CCITT-FALSE.
 */
#include "crc16.h"

static uint16_t crc_table[256];
static int      crc_table_ready = 0;

static void crc16_build_table(void)
{
    for (uint32_t i = 0; i < 256u; i++)
    {
        uint16_t c = (uint16_t)(i << 8);
        for (int b = 0; b < 8; b++)
        {
            c = (c & 0x8000u) ? (uint16_t)((c << 1) ^ 0x1021u) : (uint16_t)(c << 1);
        }
        crc_table[i] = c;
    }
    crc_table_ready = 1;
}

uint16_t crc16_ccitt_update(uint16_t crc, const uint8_t *data, size_t len)
{
    if (!crc_table_ready)
    {
        crc16_build_table();
    }
    while (len--)
    {
        crc = (uint16_t)((crc << 8) ^ crc_table[((crc >> 8) ^ *data++) & 0xFFu]);
    }
    return crc;
}

uint16_t crc16_ccitt(const uint8_t *data, size_t len)
{
    return crc16_ccitt_update(CRC16_INIT, data, len);
}
