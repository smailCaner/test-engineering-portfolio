/**
 * @file    usb_io.h
 * @brief   USB CDC transport: ISR-fed RX ring buffer with line assembly,
 *          blocking TX with timeout.
 */
#ifndef USB_IO_H
#define USB_IO_H

#include <stdint.h>
#include <stddef.h>

#define USB_IO_RX_RING_SIZE   1024u   /* must be a power of two */
#define USB_IO_LINE_MAX       128u
#define USB_IO_TX_TIMEOUT_MS  1000u

/* Called from CDC_Receive_FS (USB ISR context). */
void usb_io_rx_isr(const uint8_t *buf, uint32_t len);

/* Returns >0: line length (copied to out, NUL-terminated, CR/LF stripped)
 *          0: no complete line yet (or empty line)
 *         -1: line exceeded USB_IO_LINE_MAX and was discarded */
int usb_io_getline(char *out, size_t out_size);

/* Blocking write. Returns 0 on success, -1 timeout, -2 USB not configured.
 * On return the buffer may be reused (transfer has completed). */
int usb_io_write(const uint8_t *data, uint32_t len);

/* printf-style text output (no float support: use integer formatting). */
int usb_io_printf(const char *fmt, ...);

uint32_t usb_io_rx_overflow_count(void);

#endif /* USB_IO_H */
