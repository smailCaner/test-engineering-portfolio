# P1 firmware — STM32F407 ADC DUT

STM32CubeIDE project: [`P1_adc_char_fw/`](P1_adc_char_fw) · CubeMX settings: [`CUBEMX_CONFIG.md`](CUBEMX_CONFIG.md)

## Architecture
| Layer | File | Role |
|---|---|---|
| Transport | `Core/Src/usb_io.c` | USB CDC (OTG FS, CN5): ISR-fed RX ring buffer, line assembly, blocking TX with timeout |
| Framing | `Core/Src/frame.c`, `crc16.c` | `A5 5A · type · seq · len · payload · CRC16` (CCITT-FALSE, little-endian) |
| Commands | `Core/Src/scpi.c` | SCPI subset, short/long form, SCPI error queue |
| Acquisition | `Core/Src/daq.c` | ADC1 IN11 (PC1) ← TIM3 TRGO, DMA2 S0 (normal); DAC1 (PA4) ← TIM6 TRGO, DMA1 S5 (circular); VREFINT; UID |
| Clock reference | `Core/Src/clkref.c` | DS3231 over I2C1 (register-level driver, bus recovery), TIM2 CH1 32-bit capture of the 1 Hz SQW |
| Glue | `Core/Src/app.c` | Main loop, status LEDs |

Both timers are clocked from the same 84 MHz APB1 timer clock → DAC stimulus and ADC sampling are frequency-locked (coherent sampling depends only on integer ratios).

## SCPI command set
See the header comment in [`Core/Inc/scpi.h`](P1_adc_char_fw/Core/Inc/scpi.h). Set commands are silent; check `SYST:ERR?`.

## Status LEDs
| LED | Meaning |
|---|---|
| LD4 green | Heartbeat (1 Hz blink) |
| LD6 blue | Acquisition running |
| LD5 red | SCPI error queue not empty |

## Wiring for P1
| From | To | Purpose |
|---|---|---|
| PA4 (DAC_OUT1) | PC1 (ADC1_IN11) | Loopback stimulus |
| DS3231 VCC / GND | 3V / GND | Reference power |
| DS3231 SDA / SCL | PB9 / PB6 | I2C1 |
| DS3231 SQW | PA15 | 1 Hz TCXO reference → TIM2_CH1 |

CS43L22 is held in reset (PD4 = Low): it shares PA4 (I2S3_WS) and sits on the same I2C1 bus.
I2C1 and TIM2 are configured in `clkref.c`, not in the `.ioc` — do not enable them in CubeMX.
