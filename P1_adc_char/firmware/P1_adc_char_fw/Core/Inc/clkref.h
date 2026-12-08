/**
 * @file    clkref.h
 * @brief   HSE clock accuracy measurement against the DS3231 TCXO (+-2 ppm, 0..40 degC).
 *
 *  DS3231 SQW (1 Hz)  -> PA15 = TIM2_CH1 (32-bit input capture, 84 MHz timer clock)
 *  DS3231 SDA / SCL   -> PB9 / PB6 = I2C1 (100 kHz, register-level driver)
 *
 *  I2C1 and TIM2 are configured in code, NOT in the .ioc file. Do not enable
 *  I2C1 or TIM2 in CubeMX for this project (duplicate TIM2_IRQHandler).
 *
 *  Each captured period is the number of 84 MHz timer ticks in one reference
 *  second. HSE error [ppm] = (period / 84e6 - 1) * 1e6.
 */
#ifndef CLKREF_H
#define CLKREF_H

#include <stdint.h>

#define CLKREF_MAX_PERIODS   4096u      /* 68 minutes at 1 Hz */

#define CLKREF_OK             0
#define CLKREF_ERR_NACK      -1
#define CLKREF_ERR_TIMEOUT   -2
#define CLKREF_ERR_BUS       -3
#define CLKREF_ERR_BUSY      -4

typedef struct
{
    uint8_t ctrl;          /* DS3231 0x0E */
    uint8_t status;        /* DS3231 0x0F (bit7 OSF: oscillator stopped flag) */
    int8_t  aging;         /* DS3231 0x10 */
    int32_t temp_c100;     /* DS3231 0x11/0x12, degC x100, 0.25 degC resolution */
} clkref_status_t;

typedef struct
{
    uint32_t pa15_level, moder15, afr15, tim2_en;
    uint32_t cr1, ccmr1, ccer, dier, sr, cnt, nvic_en, irq_count;
} clkref_diag_t;

void     clkref_init(void);
void     clkref_diag(clkref_diag_t *d);
int      clkref_ref_init(uint8_t *osf_before);  /* enable 1 Hz SQW, clear OSF */
int      clkref_ref_status(clkref_status_t *st);
void     clkref_start(void);
void     clkref_stop(void);
uint32_t clkref_count(void);
uint32_t clkref_period(uint32_t i);
uint32_t clkref_overcaptures(void);
int      clkref_running(void);

#endif /* CLKREF_H */
