/**
 * @file    daq.c
 * @brief   ADC/DAC acquisition engine. See daq.h.
 *
 * Notes
 *  - ADC DMA is forced to NORMAL mode at runtime (CubeMX generates CIRCULAR):
 *    the transfer stops by itself after n samples, so a late interrupt can never
 *    overwrite the start of the buffer.
 *  - DAC DMA stays CIRCULAR: the waveform table is played back continuously.
 *  - CS43L22 shares PA4 (I2S3_WS); it is held in reset (PD4 = Low, gpio.c).
 */
#include "daq.h"
#include "main.h"
#include "adc.h"
#include "dac.h"
#include "tim.h"
#include <math.h>

#ifndef M_PI
#define M_PI 3.14159265358979323846
#endif

#define P1_VREFINT_CAL_ADDR    ((const uint16_t *)0x1FFF7A2Au)  /* @ VDDA = 3.3 V, 30 degC */
#define VREFINT_CAL_VDDA_UV 3300000ull
#define UID_BASE_ADDR       ((const uint32_t *)0x1FFF7A10u)
#define VREF_AVG_N          64u

extern DMA_HandleTypeDef hdma_adc1;

static uint16_t acq_buf[DAQ_ACQ_MAX_SAMPLES];
static uint16_t dac_table[DAQ_DAC_MAX_POINTS];
static dac_cfg_t dac_cfg = { DAC_MODE_OFF, 0, 0, 0, 0, 0 };

static volatile uint8_t acq_done = 0;

/* ------------------------------------------------------------------------- */
uint32_t daq_timer_clock_hz(void)
{
    /* APB1 timers run at 2x PCLK1 when the APB1 prescaler is not 1 */
    uint32_t pclk1 = HAL_RCC_GetPCLK1Freq();
    return ((RCC->CFGR & RCC_CFGR_PPRE1) < RCC_CFGR_PPRE1_DIV2) ? pclk1 : 2u * pclk1;
}

static uint32_t arr_from_hz(uint32_t hz)
{
    uint32_t clk = daq_timer_clock_hz();
    return (uint32_t)(((uint64_t)clk + hz / 2u) / hz) - 1u;   /* rounded */
}

static void adc_config_acquisition(void)
{
    ADC_ChannelConfTypeDef ch = {0};

    hadc1.Init.ExternalTrigConvEdge  = ADC_EXTERNALTRIGCONVEDGE_RISING;
    hadc1.Init.ExternalTrigConv      = ADC_EXTERNALTRIGCONV_T3_TRGO;
    hadc1.Init.DMAContinuousRequests = DISABLE;   /* NORMAL DMA: one block */
    hadc1.Init.ContinuousConvMode    = DISABLE;
    if (HAL_ADC_Init(&hadc1) != HAL_OK)
    {
        Error_Handler();
    }
    ch.Channel      = ADC_CHANNEL_11;
    ch.Rank         = 1;
    ch.SamplingTime = ADC_SAMPLETIME_56CYCLES;
    if (HAL_ADC_ConfigChannel(&hadc1, &ch) != HAL_OK)
    {
        Error_Handler();
    }
}

void daq_init(void)
{
    /* ADC DMA: CIRCULAR -> NORMAL */
    HAL_DMA_DeInit(&hdma_adc1);
    hdma_adc1.Init.Mode = DMA_NORMAL;
    if (HAL_DMA_Init(&hdma_adc1) != HAL_OK)
    {
        Error_Handler();
    }
    __HAL_LINKDMA(&hadc1, DMA_Handle, hdma_adc1);

    adc_config_acquisition();
    (void)daq_set_srate_hz(100000u);

    /* DAC idle at mid-scale */
    (void)daq_dac_dc(2048u);
}

/* ---------------------------- sample rate -------------------------------- */
int daq_set_srate_hz(uint32_t fs_hz)
{
    if ((fs_hz == 0u) || (fs_hz > DAQ_ADC_FS_MAX_HZ))
    {
        return DAQ_ERR_RANGE;
    }
    uint32_t arr = arr_from_hz(fs_hz);
    if (arr > 0xFFFFu)
    {
        return DAQ_ERR_RANGE;            /* TIM3 is 16-bit, PSC = 0 */
    }
    HAL_TIM_Base_Stop(&htim3);
    __HAL_TIM_SET_AUTORELOAD(&htim3, arr);
    __HAL_TIM_SET_COUNTER(&htim3, 0);
    return DAQ_OK;
}

uint32_t daq_get_tim3_arr(void)
{
    return __HAL_TIM_GET_AUTORELOAD(&htim3);
}

/* -------------------------------- DAC ------------------------------------ */
static int dac_start_table(uint32_t upd_hz, uint32_t npts)
{
    if ((upd_hz == 0u) || (upd_hz > DAQ_DAC_UPD_MAX_HZ))
    {
        return DAQ_ERR_RANGE;
    }
    uint32_t arr = arr_from_hz(upd_hz);
    if (arr > 0xFFFFu)
    {
        return DAQ_ERR_RANGE;
    }
    __HAL_TIM_SET_AUTORELOAD(&htim6, arr);
    __HAL_TIM_SET_COUNTER(&htim6, 0);
    if (HAL_DAC_Start_DMA(&hdac, DAC_CHANNEL_1, (uint32_t *)dac_table, npts,
                          DAC_ALIGN_12B_R) != HAL_OK)
    {
        return DAQ_ERR_HAL;
    }
    if (HAL_TIM_Base_Start(&htim6) != HAL_OK)
    {
        return DAQ_ERR_HAL;
    }
    dac_cfg.tim6_arr = arr;
    dac_cfg.npts     = npts;
    return DAQ_OK;
}

void daq_dac_off(void)
{
    HAL_TIM_Base_Stop(&htim6);
    HAL_DAC_Stop_DMA(&hdac, DAC_CHANNEL_1);
    dac_cfg.mode = DAC_MODE_OFF;
}

int daq_dac_sine(uint32_t upd_hz, uint32_t npts, uint32_t cycles,
                 uint32_t amp, uint32_t offset)
{
    if ((npts < 16u) || (npts > DAQ_DAC_MAX_POINTS) ||
        (cycles == 0u) || (2u * cycles >= npts) ||
        (amp > offset) || (offset + amp > DAQ_CODE_MAX))
    {
        return DAQ_ERR_RANGE;
    }
    daq_dac_off();

    const double w = 2.0 * M_PI * (double)cycles / (double)npts;
    for (uint32_t i = 0; i < npts; i++)
    {
        double v = (double)offset + (double)amp * sin(w * (double)i);
        long   c = lround(v);
        if (c < 0)                  { c = 0; }
        if (c > (long)DAQ_CODE_MAX) { c = (long)DAQ_CODE_MAX; }
        dac_table[i] = (uint16_t)c;
    }

    int st = dac_start_table(upd_hz, npts);
    if (st == DAQ_OK)
    {
        dac_cfg.mode   = DAC_MODE_SINE;
        dac_cfg.cycles = cycles;
        dac_cfg.amp    = amp;
        dac_cfg.offset = offset;
    }
    return st;
}

int daq_dac_dc(uint32_t code)
{
    if (code > DAQ_CODE_MAX)
    {
        return DAQ_ERR_RANGE;
    }
    daq_dac_off();
    /* The DAC is hardware-triggered, so DC is played as a constant 16-point table. */
    for (uint32_t i = 0; i < 16u; i++)
    {
        dac_table[i] = (uint16_t)code;
    }
    int st = dac_start_table(100000u, 16u);
    if (st == DAQ_OK)
    {
        dac_cfg.mode   = DAC_MODE_DC;
        dac_cfg.cycles = 0;
        dac_cfg.amp    = 0;
        dac_cfg.offset = code;
    }
    return st;
}

const dac_cfg_t *daq_dac_get_cfg(void)
{
    return &dac_cfg;
}

/* ------------------------------ acquisition ------------------------------ */
void HAL_ADC_ConvCpltCallback(ADC_HandleTypeDef *hadc)
{
    if (hadc->Instance == ADC1)
    {
        HAL_TIM_Base_Stop(&htim3);   /* no more triggers */
        acq_done = 1;
    }
}

int daq_acquire(uint32_t n)
{
    if ((n == 0u) || (n > DAQ_ACQ_MAX_SAMPLES))
    {
        return DAQ_ERR_RANGE;
    }
    uint32_t arr      = daq_get_tim3_arr();
    uint32_t clk      = daq_timer_clock_hz();
    uint32_t dur_ms   = (uint32_t)(((uint64_t)n * (arr + 1u) * 1000u) / clk);
    uint32_t tout_ms  = dur_ms + 100u;

    HAL_TIM_Base_Stop(&htim3);
    __HAL_TIM_SET_COUNTER(&htim3, 0);
    acq_done = 0;

    if (HAL_ADC_Start_DMA(&hadc1, (uint32_t *)acq_buf, n) != HAL_OK)
    {
        return DAQ_ERR_HAL;
    }
    HAL_GPIO_WritePin(LD6_GPIO_Port, LD6_Pin, GPIO_PIN_SET);      /* blue: busy */
    HAL_TIM_Base_Start(&htim3);

    uint32_t t0 = HAL_GetTick();
    int st = DAQ_OK;
    while (!acq_done)
    {
        if ((HAL_GetTick() - t0) > tout_ms)
        {
            st = DAQ_ERR_TIMEOUT;     /* e.g. ADC overrun stopped the DMA */
            break;
        }
    }
    HAL_TIM_Base_Stop(&htim3);
    HAL_ADC_Stop_DMA(&hadc1);
    __HAL_ADC_CLEAR_FLAG(&hadc1, ADC_FLAG_OVR);
    HAL_GPIO_WritePin(LD6_GPIO_Port, LD6_Pin, GPIO_PIN_RESET);
    return st;
}

const uint16_t *daq_buffer(void)
{
    return acq_buf;
}

/* ------------------------------- VREFINT --------------------------------- */
int daq_measure_vdda(uint32_t *vdda_uv, uint32_t *vrefint_raw_x64, uint16_t *vrefint_cal)
{
    ADC_ChannelConfTypeDef ch = {0};
    uint32_t sum = 0;
    int st = DAQ_OK;

    HAL_TIM_Base_Stop(&htim3);
    HAL_ADC_Stop(&hadc1);

    /* Temporary configuration: software trigger, VREFINT, long sampling (>= 10 us) */
    hadc1.Init.ExternalTrigConvEdge  = ADC_EXTERNALTRIGCONVEDGE_NONE;
    hadc1.Init.ExternalTrigConv      = ADC_SOFTWARE_START;
    hadc1.Init.DMAContinuousRequests = DISABLE;
    if (HAL_ADC_Init(&hadc1) != HAL_OK)
    {
        Error_Handler();
    }
    ch.Channel      = ADC_CHANNEL_VREFINT;      /* also sets TSVREFE */
    ch.Rank         = 1;
    ch.SamplingTime = ADC_SAMPLETIME_480CYCLES;  /* 22.9 us @ 21 MHz */
    if (HAL_ADC_ConfigChannel(&hadc1, &ch) != HAL_OK)
    {
        Error_Handler();
    }
    HAL_Delay(2);                                /* VREFINT start-up time */

    for (uint32_t i = 0; i < VREF_AVG_N; i++)
    {
        HAL_ADC_Start(&hadc1);
        if (HAL_ADC_PollForConversion(&hadc1, 10) != HAL_OK)
        {
            st = DAQ_ERR_TIMEOUT;
            break;
        }
        sum += HAL_ADC_GetValue(&hadc1);
    }
    HAL_ADC_Stop(&hadc1);

    /* Restore acquisition configuration */
    adc_config_acquisition();

    if ((st != DAQ_OK) || (sum == 0u))
    {
        return (st != DAQ_OK) ? st : DAQ_ERR_HAL;
    }
    uint16_t cal = *P1_VREFINT_CAL_ADDR;
    *vrefint_cal     = cal;
    *vrefint_raw_x64 = sum;
    /* VDDA = 3.3 V * CAL / mean(raw) = 3.3 V * CAL * N / sum */
    *vdda_uv = (uint32_t)((VREFINT_CAL_VDDA_UV * cal * VREF_AVG_N + sum / 2u) / sum);
    return DAQ_OK;
}

void daq_read_uid(uint32_t uid[3])
{
    uid[0] = UID_BASE_ADDR[0];
    uid[1] = UID_BASE_ADDR[1];
    uid[2] = UID_BASE_ADDR[2];
}
