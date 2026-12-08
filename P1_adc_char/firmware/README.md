# P1 firmware — STM32F407 ADC DUT

STM32CubeIDE project: [`P1_adc_char_fw/`](P1_adc_char_fw) · CubeMX settings: [`CUBEMX_CONFIG.md`](CUBEMX_CONFIG.md)

## Architecture
| Layer | File | Role |
|---|---|---|
| Transport | `Core/Src/usb_io.c` | USB CDC (OTG FS, CN5): ISR-fed RX ring buffer, line assembly, blocking TX with timeout |
| Framing | `Core/Src/frame.c`, `crc16.c` | `A5 5A · type · seq · len · payload · CRC16` (CCITT-FALSE, little-endian) |
| Commands | `Core/Src/scpi.c` | SCPI subset, short/long form, SCPI error queue |
| Acquisition | `Core/Src/daq.c` | ADC1 IN11 (PC1) ← TIM3 TRGO, DMA2 S0 (normal); DAC1 (PA4) ← TIM6 TRGO, DMA1 S5 (circular); VREFINT; UID |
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
`PA4 (DAC_OUT1) → PC1 (ADC1_IN11)` jumper. CS43L22 held in reset (PD4 = Low) because it shares PA4.
