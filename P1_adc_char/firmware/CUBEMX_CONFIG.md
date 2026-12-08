# P1.1 — STM32CubeMX configuration (STM32F407G-DISC1)

Project name: `P1_adc_char_fw` · Location: `P1_adc_char/firmware/` · Toolchain: STM32CubeIDE

## Clock (HSE 8 MHz → 168 MHz)
| Item | Value |
|---|---|
| RCC → HSE | Crystal/Ceramic Resonator |
| PLL source | HSE, M = 8, N = 336, P = /2, Q = 7 |
| SYSCLK / HCLK | 168 MHz |
| APB1 | /4 → 42 MHz (timer clock 84 MHz) |
| APB2 | /2 → 84 MHz (timer clock 168 MHz) |
| 48 MHz clock (USB) | 48 MHz (must be exact) |

## Pins & peripherals
| Peripheral | Setting | Pin |
|---|---|---|
| SYS | Debug: Serial Wire | PA13/PA14 |
| USB_OTG_FS | Mode: Device_Only, VBUS sensing off | PA11/PA12 (CN5) |
| USB_DEVICE (middleware) | Class: Communication Device Class (Virtual Port Com) | — |
| ADC1 | IN11 | PC1 |
| DAC | OUT1 Configuration, Output Buffer: Enable, Trigger: Timer 6 Trigger Out event | PA4 |
| TIM3 | Clock Source: Internal Clock, Trigger Event Selection: Update Event (ADC trigger) | — |
| TIM6 | Activated, Trigger Event Selection: Update Event (DAC trigger) | — |
| GPIO | Output, initial level **Low** — holds CS43L22 in reset (shares PA4) | PD4 |
| GPIO | Output, Low — status LEDs (green/orange/red/blue) | PD12–PD15 |

## ADC1
| Parameter | Value |
|---|---|
| Clock prescaler | PCLK2 / 4 (21 MHz) |
| Resolution | 12 bits |
| Data alignment | Right |
| Scan / Continuous / Discontinuous | Disabled / Disabled / Disabled |
| DMA Continuous Requests | Enabled |
| End of conversion selection | EOC flag at the end of single channel conversion |
| External trigger | Timer 3 Trigger Out event, Rising edge |
| Rank 1 | Channel 11, Sampling time 56 cycles |
| DMA | DMA2 Stream 0, Peripheral→Memory, Circular in CubeMX — **switched to Normal at runtime by `daq_init()`** (one block per acquisition), Half Word / Half Word |

## DAC
| DMA | DMA1 Stream 5, Memory→Peripheral, **Circular**, Half Word / Half Word, memory increment |
|---|---|

## Timers (period set at runtime by firmware)
| Timer | Prescaler | Period (placeholder) |
|---|---|---|
| TIM3 | 0 | 839 (100 kS/s @ 84 MHz) |
| TIM6 | 0 | 839 |

## NVIC
Enable: DMA2 Stream0, DMA1 Stream5, USB On The Go FS global interrupt.

## USB_DEVICE parameters
| Parameter | Value |
|---|---|
| APP_RX_DATA_SIZE / APP_TX_DATA_SIZE | 2048 / 2048 |
| PRODUCT_STRING | `P1 ADC Test DUT` |

## Project Manager
| Parameter | Value |
|---|---|
| Minimum Heap / Stack | 0x800 / 0x1000 |
| Code Generator | ☑ Generate peripheral initialization as a pair of .c/.h files per peripheral |
| Code Generator | ☑ Keep User Code when re-generating |

## Configured in code, not in CubeMX
| Peripheral | Pins | File |
|---|---|---|
| I2C1 (100 kHz, register level) | PB6 SCL, PB9 SDA | `Core/Src/clkref.c` |
| TIM2 CH1 input capture (32-bit) + `TIM2_IRQHandler` | PA15 | `Core/Src/clkref.c` |

Leave I2C1 and TIM2 **disabled** in the `.ioc`; enabling them would generate a second `TIM2_IRQHandler`.
