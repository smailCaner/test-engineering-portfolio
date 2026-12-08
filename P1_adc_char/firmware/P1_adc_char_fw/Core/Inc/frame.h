/**
 * @file    frame.h
 * @brief   Binary frame format (little-endian):
 *
 *   offset  size  field
 *   0       1     SYNC0 = 0xA5
 *   1       1     SYNC1 = 0x5A
 *   2       1     TYPE
 *   3       2     SEQ          (uint16, starts at 0 for every transfer)
 *   5       2     LEN          (uint16, payload bytes, <= FRAME_MAX_PAYLOAD)
 *   7       LEN   PAYLOAD
 *   7+LEN   2     CRC16        (CRC-16/CCITT-FALSE over TYPE..PAYLOAD)
 *
 * Frame types:
 *   0x01 FRAME_ADC_DATA : payload = uint16 ADC codes
 *   0x02 FRAME_ACQ_END  : payload = uint32 n_samples, uint32 tim3_arr,
 *                                   uint32 status (0 = OK), uint32 n_data_frames
 */
#ifndef FRAME_H
#define FRAME_H

#include <stdint.h>

#define FRAME_SYNC0          0xA5u
#define FRAME_SYNC1          0x5Au
#define FRAME_HEADER_SIZE    7u
#define FRAME_CRC_SIZE       2u
#define FRAME_MAX_PAYLOAD    1024u

#define FRAME_ADC_DATA       0x01u
#define FRAME_ACQ_END        0x02u

/* Returns 0 on success, negative on transport error. */
int frame_send(uint8_t type, uint16_t seq, const uint8_t *payload, uint16_t len);

#endif /* FRAME_H */
