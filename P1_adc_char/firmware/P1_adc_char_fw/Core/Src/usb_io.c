/**
 * @file    usb_io.c
 * @brief   USB CDC transport layer.
 *          RX: single-producer (USB ISR) / single-consumer (main loop) ring buffer.
 *          TX: blocking, waits for completion so caller buffers can be reused.
 */
#include "usb_io.h"
#include "usbd_cdc_if.h"
#include "usb_device.h"
#include "stm32f4xx_hal.h"
#include <stdarg.h>
#include <stdio.h>
#include <string.h>

extern USBD_HandleTypeDef hUsbDeviceFS;

#define RX_MASK (USB_IO_RX_RING_SIZE - 1u)

static volatile uint8_t  rx_ring[USB_IO_RX_RING_SIZE];
static volatile uint32_t rx_head = 0;   /* written by ISR  */
static volatile uint32_t rx_tail = 0;   /* written by main */
static volatile uint32_t rx_overflow = 0;

static char   line_acc[USB_IO_LINE_MAX];
static size_t line_len = 0;
static int    line_too_long = 0;

void usb_io_rx_isr(const uint8_t *buf, uint32_t len)
{
    for (uint32_t i = 0; i < len; i++)
    {
        uint32_t next = (rx_head + 1u) & RX_MASK;
        if (next == rx_tail)
        {
            rx_overflow++;          /* drop byte, count it */
            continue;
        }
        rx_ring[rx_head] = buf[i];
        rx_head = next;
    }
}

int usb_io_getline(char *out, size_t out_size)
{
    while (rx_tail != rx_head)
    {
        char c = (char)rx_ring[rx_tail];
        rx_tail = (rx_tail + 1u) & RX_MASK;

        if (c == '\r')
        {
            continue;
        }
        if (c == '\n')
        {
            if (line_too_long)
            {
                line_too_long = 0;
                line_len = 0;
                return -1;
            }
            size_t n = (line_len < out_size - 1u) ? line_len : out_size - 1u;
            memcpy(out, line_acc, n);
            out[n] = '\0';
            line_len = 0;
            return (int)n;
        }
        if (line_len < sizeof(line_acc) - 1u)
        {
            line_acc[line_len++] = c;
        }
        else
        {
            line_too_long = 1;
        }
    }
    return 0;
}

static int usb_ready(void)
{
    return (hUsbDeviceFS.dev_state == USBD_STATE_CONFIGURED) &&
           (hUsbDeviceFS.pClassData != NULL);
}

static int wait_tx_idle(uint32_t t0)
{
    USBD_CDC_HandleTypeDef *hcdc = (USBD_CDC_HandleTypeDef *)hUsbDeviceFS.pClassData;
    while (hcdc->TxState != 0u)
    {
        if ((HAL_GetTick() - t0) > USB_IO_TX_TIMEOUT_MS)
        {
            return -1;
        }
    }
    return 0;
}

int usb_io_write(const uint8_t *data, uint32_t len)
{
    if (!usb_ready())
    {
        return -2;
    }
    uint32_t t0 = HAL_GetTick();
    while (len > 0u)
    {
        uint16_t chunk = (len > 4096u) ? 4096u : (uint16_t)len;
        if (wait_tx_idle(t0) != 0)
        {
            return -1;
        }
        if (CDC_Transmit_FS((uint8_t *)data, chunk) != USBD_OK)
        {
            return -1;
        }
        data += chunk;
        len  -= chunk;
        t0 = HAL_GetTick();
    }
    return wait_tx_idle(t0);
}

int usb_io_printf(const char *fmt, ...)
{
    static char txt[256];
    va_list ap;
    va_start(ap, fmt);
    int n = vsnprintf(txt, sizeof(txt), fmt, ap);
    va_end(ap);
    if (n < 0)
    {
        return -1;
    }
    if ((size_t)n >= sizeof(txt))
    {
        n = (int)sizeof(txt) - 1;
    }
    return usb_io_write((const uint8_t *)txt, (uint32_t)n);
}

uint32_t usb_io_rx_overflow_count(void)
{
    return rx_overflow;
}
