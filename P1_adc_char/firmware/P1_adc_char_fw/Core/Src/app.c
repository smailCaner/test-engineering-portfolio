/**
 * @file    app.c
 * @brief   Main loop: SCPI line handling + status LEDs.
 *          LD4 green  : heartbeat (1 Hz)
 *          LD6 blue   : acquisition running (driven by daq.c)
 *          LD5 red    : SCPI error queue not empty
 */
#include "app.h"
#include "main.h"
#include "daq.h"
#include "scpi.h"
#include "usb_io.h"
#include "clkref.h"

void app_init(void)
{
    scpi_init();
    daq_init();
    clkref_init();
}

void app_loop(void)
{
    static char     line[USB_IO_LINE_MAX];
    static uint32_t t_led = 0;

    int n = usb_io_getline(line, sizeof(line));
    if (n > 0)
    {
        scpi_execute(line);
    }
    else if (n < 0)
    {
        scpi_push_error(-102, "Syntax error; line too long");
    }

    if ((HAL_GetTick() - t_led) >= 500u)
    {
        t_led = HAL_GetTick();
        HAL_GPIO_TogglePin(LD4_GPIO_Port, LD4_Pin);
    }
    HAL_GPIO_WritePin(LD5_GPIO_Port, LD5_Pin,
                      scpi_error_pending() ? GPIO_PIN_SET : GPIO_PIN_RESET);
}
