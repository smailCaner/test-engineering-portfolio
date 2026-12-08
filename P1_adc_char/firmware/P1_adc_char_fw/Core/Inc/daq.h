/**
 * @file    daq.h
 * @brief   Data acquisition: ADC1 (PC1/IN11) triggered by TIM3 TRGO, DMA2 Stream0;
 *          DAC1 (PA4) waveform playback triggered by TIM6 TRGO, DMA1 Stream5.
 *          Both timers run from the same APB1 timer clock (84 MHz), so the DAC
 *          stimulus and the ADC sampling are frequency-locked (coherent).
 */
#ifndef DAQ_H
#define DAQ_H

#include <stdint.h>

#define DAQ_ACQ_MAX_SAMPLES   32768u      /* 64 KB buffer in SRAM1 */
#define DAQ_DAC_MAX_POINTS    4096u
#define DAQ_ADC_FS_MAX_HZ     250000u     /* 56-cycle sampling + 12 cycles @ 21 MHz */
#define DAQ_DAC_UPD_MAX_HZ    1000000u
#define DAQ_CODE_MAX          4095u

/* Status / error codes (also used as ACQ_END status) */
#define DAQ_OK                0
#define DAQ_ERR_RANGE        -1
#define DAQ_ERR_TIMEOUT      -2
#define DAQ_ERR_HAL          -3

typedef enum { DAC_MODE_OFF = 0, DAC_MODE_SINE, DAC_MODE_DC } dac_mode_t;

typedef struct
{
    dac_mode_t mode;
    uint32_t   tim6_arr;
    uint32_t   npts;
    uint32_t   cycles;
    uint32_t   amp;
    uint32_t   offset;
} dac_cfg_t;

void     daq_init(void);
uint32_t daq_timer_clock_hz(void);

int      daq_set_srate_hz(uint32_t fs_hz);
uint32_t daq_get_tim3_arr(void);

int      daq_dac_sine(uint32_t upd_hz, uint32_t npts, uint32_t cycles,
                      uint32_t amp, uint32_t offset);
int      daq_dac_dc(uint32_t code);
void     daq_dac_off(void);
const dac_cfg_t *daq_dac_get_cfg(void);

/* Acquires n samples into the internal buffer (blocking). */
int      daq_acquire(uint32_t n);
const uint16_t *daq_buffer(void);

/* VDDA from VREFINT and the factory calibration value (measured at 3.3 V). */
int      daq_measure_vdda(uint32_t *vdda_uv, uint32_t *vrefint_raw_x64, uint16_t *vrefint_cal);

void     daq_read_uid(uint32_t uid[3]);

#endif /* DAQ_H */
