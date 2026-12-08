# Roadmap & Task Codes

Order: **H → P1 → P6 → P3 → P2 → P4 → P5**, B tasks run in parallel after P1.
Status: ☐ todo · ◐ in progress · ☑ done

## H — Setup
| Code | Task | Status |
|---|---|---|
| H.1 | MATLAB & toolbox check (all licensed, student, Windows) | ☑ |
| H.2 | Board profile: STM32F407G-DISC1 (MB997D), STM32CubeIDE 2.3.0, host link = USB CDC on CN5 | ☑ |
| H.3 | Repository skeleton (github.com/smailCaner/test-engineering-portfolio) | ☑ |
| H.4 | Test plan & test report templates | ☑ |

## P1 — STM32F407 ADC characterization (DAC→ADC loopback)
| Code | Task | Status |
|---|---|---|
| P1.1 | Firmware: ADC1+DMA, DAC1+TIM6+DMA, USB CDC, SCPI parser, binary frames + CRC16 | ◐ |
| P1.2 | `adc_acquire.m`: SCPI control, frame decode, CRC/sequence check, calibration | ☐ |
| P1.3 | Coherent sampling plan, DAC sine generation, HSE clock accuracy vs. DS3231 SQW (TIM2 input capture) | ☐ |
| P1.4 | `adc_dynamic_test.m`: FFT → SNR, SINAD, THD, SFDR, ENOB (loopback chain) | ☐ |
| P1.5 | `adc_static_test.m`: noise histogram (noise-free bits), DAC ramp transfer curve, DMM-referenced gain/offset, 10-run repeatability | ☐ |
| P1.6 | `adc_limits.json` & PASS/FAIL engine | ☐ |
| P1.7 | One-command HTML/PDF report | ☐ |
| P1.8 | Test plan / report / README | ☐ |
| P1.9 | Concept & interview drill | ☐ |

## P6 — End-of-line test fixture
Tester: STM32F407. DUTs: DS3231+24C32 module, 2× SSD1306. Operator UI: MATLAB App (no UI hardware).
| Code | Task | Status |
|---|---|---|
| P6.1 | Test specification, limits from datasheets, fixture wiring | ☐ |
| P6.2 | I²C presence test, bus-stuck detection & recovery | ☐ |
| P6.3 | EEPROM: checkerboard, address-in-address, March C-, page-boundary, write-cycle time (ACK polling) | ☐ |
| P6.4 | RTC: set/readback, SQW frequency cross-check, temperature sanity, drift vs. PC NTP (ppm) | ☐ |
| P6.5 | OLED: I²C functional + visual pattern with operator confirmation in app | ☐ |
| P6.6 | Serial-number programming to EEPROM (SN + date + CRC) | ☐ |
| P6.7 | MATLAB operator app (start, live step status, verdict) | ☐ |
| P6.8 | Per-unit HTML report, CSV test database, yield & test-time statistics | ☐ |
| P6.9 | Fault injection: verify the tester catches every injected fault | ☐ |
| P6.10 | Documentation & concept drill | ☐ |

## P3 — ESP32 RF link test (single ESP32 as SoftAP, PC as station)
| Code | Task | Status |
|---|---|---|
| P3.1 | ESP32 firmware: SoftAP, UDP echo, SeqID, RSSI per station, settable channel/TX power | ☐ |
| P3.2 | `rf_acquire.m` (`udpport`) | ☐ |
| P3.3 | Measurement matrix: distance × channel × LOS/NLOS × TX power | ☐ |
| P3.4 | Data collection | ☐ |
| P3.5 | `rf_analyze.m`: PER, RSSI stats, log-distance path-loss fit, 95 % CI | ☐ |
| P3.6 | Documentation & concept drill | ☐ |

## P2 — FIR filter HIL verification
| Code | Task | Status |
|---|---|---|
| P2.1 | `designfilt` & spec table | ☐ |
| P2.2 | `fir_coeffs.h` (float32 & Q15) | ☐ |
| P2.3 | STM32 CMSIS-DSP HIL firmware | ☐ |
| P2.4 | `hil_run.m` (impulse, sweep, noise) | ☐ |
| P2.5 | `filter_verify.m` (golden reference & frequency mask) | ☐ |
| P2.6 | float32 vs. Q15 & DWT CPU load | ☐ |
| P2.7 | Documentation & concept drill | ☐ |

## P4 — BER / EVM test bench
| Code | Task | Status |
|---|---|---|
| P4.1 | `ber_qpsk.m` (RRC + AWGN) | ☐ |
| P4.2 | BER–Eb/N0 sweep vs. theory | ☐ |
| P4.3 | `ber_bench.m` (16-QAM, EVM, constellation) | ☐ |
| P4.4 | Impairments: CFO, phase noise, IQ imbalance | ☐ |
| P4.5 | (Optional) RTL-SDR capture — skipped (no hardware) | — |
| P4.6 | Documentation & concept drill | ☐ |

## P5 — Automated test framework
| Code | Task | Status |
|---|---|---|
| P5.1 | Architecture & central `test_config.json` | ☐ |
| P5.2 | `matlab.unittest` test classes | ☐ |
| P5.3 | Simulation / replay mode (no hardware) | ☐ |
| P5.4 | `run_all_tests.m` & aggregate HTML report | ☐ |
| P5.5 | Main README | ☐ |

## B — Career (parallel after P1)
B.1 measurable CV bullets · B.2 per-posting CV tailoring · B.3 LinkedIn technical posts · B.4 2-minute project pitches · B.5 mock technical interview
