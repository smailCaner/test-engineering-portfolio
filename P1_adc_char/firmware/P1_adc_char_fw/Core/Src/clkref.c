/**
 * @file    clkref.c
 * @brief   DS3231 reference (I2C1, register level) + TIM2 CH1 period capture.
 *          I2C read sequences follow RM0090 §27.3.3 (N = 1, N = 2, N > 2).
 */
#include "clkref.h"
#include "main.h"

#define DS3231_ADDR      0x68u
#define I2C_TIMEOUT_MS   10u
#define I2C_SPEED_HZ     100000u

static volatile uint32_t periods[CLKREF_MAX_PERIODS];
static volatile uint32_t n_periods   = 0;
static volatile uint32_t last_cap    = 0;
static volatile uint32_t have_last   = 0;
static volatile uint32_t running     = 0;
static volatile uint32_t overcapture = 0;
static volatile uint32_t irq_count   = 0;   /* every CC1 event, running or not */

/* ============================== I2C1 =================================== */
static void delay_us(uint32_t us)
{
    uint32_t n = us * (SystemCoreClock / 4000000u);   /* ~4 cycles per loop */
    while (n--) { __NOP(); }
}

/* Clock out a slave that holds SDA low (e.g. after a reset mid-transfer). */
static void i2c_bus_recover(void)
{
    GPIO_InitTypeDef g = {0};
    g.Pin   = GPIO_PIN_6 | GPIO_PIN_9;
    g.Mode  = GPIO_MODE_OUTPUT_OD;
    g.Pull  = GPIO_NOPULL;
    g.Speed = GPIO_SPEED_FREQ_LOW;
    HAL_GPIO_WritePin(GPIOB, GPIO_PIN_6 | GPIO_PIN_9, GPIO_PIN_SET);
    HAL_GPIO_Init(GPIOB, &g);
    delay_us(10);
    for (int i = 0; i < 9 && HAL_GPIO_ReadPin(GPIOB, GPIO_PIN_9) == GPIO_PIN_RESET; i++)
    {
        HAL_GPIO_WritePin(GPIOB, GPIO_PIN_6, GPIO_PIN_RESET); delay_us(5);
        HAL_GPIO_WritePin(GPIOB, GPIO_PIN_6, GPIO_PIN_SET);   delay_us(5);
    }
    /* STOP condition: SDA low -> high while SCL high */
    HAL_GPIO_WritePin(GPIOB, GPIO_PIN_9, GPIO_PIN_RESET); delay_us(5);
    HAL_GPIO_WritePin(GPIOB, GPIO_PIN_6, GPIO_PIN_SET);   delay_us(5);
    HAL_GPIO_WritePin(GPIOB, GPIO_PIN_9, GPIO_PIN_SET);   delay_us(5);
}

static void i2c_hw_init(void)
{
    GPIO_InitTypeDef g = {0};
    __HAL_RCC_GPIOB_CLK_ENABLE();
    __HAL_RCC_I2C1_CLK_ENABLE();

    i2c_bus_recover();

    g.Pin       = GPIO_PIN_6 | GPIO_PIN_9;      /* PB6 SCL, PB9 SDA */
    g.Mode      = GPIO_MODE_AF_OD;
    g.Pull      = GPIO_NOPULL;                  /* module has 4.7k pull-ups */
    g.Speed     = GPIO_SPEED_FREQ_HIGH;
    g.Alternate = GPIO_AF4_I2C1;
    HAL_GPIO_Init(GPIOB, &g);

    uint32_t pclk1 = HAL_RCC_GetPCLK1Freq();
    I2C1->CR1   = I2C_CR1_SWRST;
    I2C1->CR1   = 0;
    I2C1->CR2   = (pclk1 / 1000000u) & I2C_CR2_FREQ;
    I2C1->CCR   = pclk1 / (2u * I2C_SPEED_HZ);              /* standard mode */
    I2C1->TRISE = (pclk1 / 1000000u) + 1u;                  /* 1000 ns max rise */
    I2C1->CR1   = I2C_CR1_PE;
}

static int i2c_wait(volatile uint32_t *reg, uint32_t mask, uint32_t t0)
{
    while ((*reg & mask) == 0u)
    {
        uint32_t sr1 = I2C1->SR1;
        if (sr1 & I2C_SR1_AF)                       { return CLKREF_ERR_NACK; }
        if (sr1 & (I2C_SR1_BERR | I2C_SR1_ARLO))    { return CLKREF_ERR_BUS; }
        if ((HAL_GetTick() - t0) > I2C_TIMEOUT_MS)  { return CLKREF_ERR_TIMEOUT; }
    }
    return CLKREF_OK;
}

static int i2c_fail(int err)
{
    I2C1->CR1 |= I2C_CR1_STOP;
    I2C1->CR1 &= ~(I2C_CR1_ACK | I2C_CR1_POS);
    I2C1->SR1 &= ~(I2C_SR1_AF | I2C_SR1_BERR | I2C_SR1_ARLO);
    if (err == CLKREF_ERR_BUS || err == CLKREF_ERR_TIMEOUT)
    {
        i2c_hw_init();                              /* full re-init incl. bus recovery */
    }
    return err;
}

static int i2c_wait_stop(uint32_t t0)
{
    while (I2C1->CR1 & I2C_CR1_STOP)
    {
        if ((HAL_GetTick() - t0) > I2C_TIMEOUT_MS) { return CLKREF_ERR_TIMEOUT; }
    }
    return CLKREF_OK;
}

#define CHK(x) do { int _e = (x); if (_e) { return i2c_fail(_e); } } while (0)
#define CLEAR_ADDR() do { (void)I2C1->SR1; (void)I2C1->SR2; } while (0)

/* START + address + register pointer (write phase) */
static int i2c_begin(uint8_t addr, uint8_t reg, uint32_t t0)
{
    while (I2C1->SR2 & I2C_SR2_BUSY)
    {
        if ((HAL_GetTick() - t0) > I2C_TIMEOUT_MS) { return CLKREF_ERR_BUSY; }
    }
    I2C1->CR1 |= I2C_CR1_START;
    int e = i2c_wait(&I2C1->SR1, I2C_SR1_SB, t0);           if (e) { return e; }
    I2C1->DR = (uint32_t)(addr << 1);
    e = i2c_wait(&I2C1->SR1, I2C_SR1_ADDR, t0);             if (e) { return e; }
    CLEAR_ADDR();
    e = i2c_wait(&I2C1->SR1, I2C_SR1_TXE, t0);              if (e) { return e; }
    I2C1->DR = reg;
    return CLKREF_OK;
}

static int i2c_write_reg(uint8_t addr, uint8_t reg, const uint8_t *d, uint32_t n)
{
    uint32_t t0 = HAL_GetTick();
    CHK(i2c_begin(addr, reg, t0));
    for (uint32_t i = 0; i < n; i++)
    {
        CHK(i2c_wait(&I2C1->SR1, I2C_SR1_TXE, t0));
        I2C1->DR = d[i];
    }
    CHK(i2c_wait(&I2C1->SR1, I2C_SR1_BTF, t0));
    I2C1->CR1 |= I2C_CR1_STOP;
    return i2c_wait_stop(t0);
}

static int i2c_read_reg(uint8_t addr, uint8_t reg, uint8_t *d, uint32_t n)
{
    uint32_t t0 = HAL_GetTick();
    if (n == 0u) { return CLKREF_OK; }
    CHK(i2c_begin(addr, reg, t0));
    CHK(i2c_wait(&I2C1->SR1, I2C_SR1_BTF, t0));

    I2C1->CR1 |= I2C_CR1_ACK;
    if (n == 2u) { I2C1->CR1 |= I2C_CR1_POS; }
    I2C1->CR1 |= I2C_CR1_START;                               /* repeated START */
    CHK(i2c_wait(&I2C1->SR1, I2C_SR1_SB, t0));
    I2C1->DR = (uint32_t)((addr << 1) | 1u);
    CHK(i2c_wait(&I2C1->SR1, I2C_SR1_ADDR, t0));

    if (n == 1u)
    {
        I2C1->CR1 &= ~I2C_CR1_ACK;
        __disable_irq();
        CLEAR_ADDR();
        I2C1->CR1 |= I2C_CR1_STOP;
        __enable_irq();
        CHK(i2c_wait(&I2C1->SR1, I2C_SR1_RXNE, t0));
        d[0] = (uint8_t)I2C1->DR;
    }
    else if (n == 2u)
    {
        CLEAR_ADDR();
        I2C1->CR1 &= ~I2C_CR1_ACK;
        CHK(i2c_wait(&I2C1->SR1, I2C_SR1_BTF, t0));
        I2C1->CR1 |= I2C_CR1_STOP;
        d[0] = (uint8_t)I2C1->DR;
        d[1] = (uint8_t)I2C1->DR;
        I2C1->CR1 &= ~I2C_CR1_POS;
    }
    else
    {
        uint32_t i = 0;
        CLEAR_ADDR();
        while ((n - i) > 3u)
        {
            CHK(i2c_wait(&I2C1->SR1, I2C_SR1_RXNE, t0));
            d[i++] = (uint8_t)I2C1->DR;
        }
        CHK(i2c_wait(&I2C1->SR1, I2C_SR1_BTF, t0));        /* N-2 in DR, N-1 in shift */
        I2C1->CR1 &= ~I2C_CR1_ACK;
        d[i++] = (uint8_t)I2C1->DR;
        CHK(i2c_wait(&I2C1->SR1, I2C_SR1_BTF, t0));
        I2C1->CR1 |= I2C_CR1_STOP;
        d[i++] = (uint8_t)I2C1->DR;
        d[i++] = (uint8_t)I2C1->DR;
    }
    return i2c_wait_stop(t0);
}

/* ============================== DS3231 ================================= */
int clkref_ref_init(uint8_t *osf_before)
{
    uint8_t st;
    int e = i2c_read_reg(DS3231_ADDR, 0x0Fu, &st, 1u);
    if (e) { return e; }
    if (osf_before) { *osf_before = (uint8_t)((st >> 7) & 1u); }

    const uint8_t ctrl = 0x00u;     /* EOSC=0 (osc on), BBSQW=0, RS=00 (1 Hz), INTCN=0 (SQW) */
    e = i2c_write_reg(DS3231_ADDR, 0x0Eu, &ctrl, 1u);
    if (e) { return e; }
    st &= (uint8_t)~0x83u;          /* clear OSF, A2F, A1F; keep EN32kHz */
    return i2c_write_reg(DS3231_ADDR, 0x0Fu, &st, 1u);
}

int clkref_ref_status(clkref_status_t *s)
{
    uint8_t r[5];
    int e = i2c_read_reg(DS3231_ADDR, 0x0Eu, r, 5u);
    if (e) { return e; }
    s->ctrl      = r[0];
    s->status    = r[1];
    s->aging     = (int8_t)r[2];
    s->temp_c100 = (int32_t)(int8_t)r[3] * 100 + (int32_t)(r[4] >> 6) * 25;
    return CLKREF_OK;
}

/* ============================== TIM2 =================================== */
static void tim2_init(void)
{
    GPIO_InitTypeDef g = {0};
    __HAL_RCC_GPIOA_CLK_ENABLE();
    __HAL_RCC_TIM2_CLK_ENABLE();

    g.Pin       = GPIO_PIN_15;                  /* PA15 = TIM2_CH1 */
    g.Mode      = GPIO_MODE_AF_PP;
    g.Pull      = GPIO_PULLUP;                  /* SQW is open drain */
    g.Speed     = GPIO_SPEED_FREQ_LOW;
    g.Alternate = GPIO_AF1_TIM2;
    HAL_GPIO_Init(GPIOA, &g);

    TIM2->CR1   = 0;
    TIM2->PSC   = 0;
    TIM2->ARR   = 0xFFFFFFFFu;
    TIM2->CCMR1 = (1u << TIM_CCMR1_CC1S_Pos)     /* CC1 = input, IC1 -> TI1 */
                | (3u << TIM_CCMR1_IC1F_Pos);    /* filter fCK_INT, N = 8 */
    TIM2->CCER  = TIM_CCER_CC1E;                 /* rising edge */
    TIM2->DIER  = TIM_DIER_CC1IE;
    TIM2->EGR   = TIM_EGR_UG;
    TIM2->SR    = 0;
    TIM2->CR1   = TIM_CR1_CEN;

    HAL_NVIC_SetPriority(TIM2_IRQn, 0, 0);
    HAL_NVIC_EnableIRQ(TIM2_IRQn);
}

void TIM2_IRQHandler(void)
{
    if (TIM2->SR & TIM_SR_CC1IF)
    {
        uint32_t cap = TIM2->CCR1;                /* read clears CC1IF */
        irq_count++;
        if (TIM2->SR & TIM_SR_CC1OF)
        {
            TIM2->SR = ~TIM_SR_CC1OF;
            overcapture++;
        }
        if (running)
        {
            if (have_last && n_periods < CLKREF_MAX_PERIODS)
            {
                periods[n_periods++] = cap - last_cap;   /* modulo 2^32 */
            }
            last_cap  = cap;
            have_last = 1;
        }
    }
}

/* ============================== API ==================================== */
void clkref_init(void)
{
    i2c_hw_init();
    tim2_init();
}

void clkref_start(void)
{
    __disable_irq();
    n_periods = 0; have_last = 0; overcapture = 0; running = 1;
    __enable_irq();
}

void clkref_stop(void)           { running = 0; }
int  clkref_running(void)        { return (int)running; }
uint32_t clkref_count(void)      { return n_periods; }
uint32_t clkref_overcaptures(void) { return overcapture; }

uint32_t clkref_period(uint32_t i)
{
    return (i < n_periods) ? periods[i] : 0u;
}

/* Snapshot of everything that must be right for the capture to work. */
void clkref_diag(clkref_diag_t *d)
{
    d->pa15_level = (GPIOA->IDR >> 15) & 1u;
    d->moder15    = (GPIOA->MODER >> 30) & 3u;          /* 2 = alternate function */
    d->afr15      = (GPIOA->AFR[1] >> 28) & 0xFu;       /* 1 = TIM2_CH1 */
    d->tim2_en    = (RCC->APB1ENR & RCC_APB1ENR_TIM2EN) ? 1u : 0u;
    d->cr1        = TIM2->CR1;
    d->ccmr1      = TIM2->CCMR1;
    d->ccer       = TIM2->CCER;
    d->dier       = TIM2->DIER;
    d->sr         = TIM2->SR;
    d->cnt        = TIM2->CNT;
    d->nvic_en    = NVIC_GetEnableIRQ(TIM2_IRQn);
    d->irq_count  = irq_count;
}
