# Test Engineering Portfolio

Hardware & embedded **test and validation** projects built around an STM32F407 (STM32F407G-DISC1) as DUT/tester, an ESP32 for RF link testing, and **MATLAB-based test automation** (SCPI over USB CDC, binary framed data with CRC16, automatic PASS/FAIL reporting).

| Project | Scope | Status |
|---|---|---|
| [P1_adc_char](P1_adc_char) | STM32F407 12-bit ADC characterization: DAC→ADC loopback (SNR, SINAD, THD, SFDR, ENOB), noise histogram, transfer curve vs. DMM reference, HSE clock accuracy vs. DS3231 TCXO | In progress |
| [P6_eol_fixture](P6_eol_fixture) | End-of-line production test fixture: STM32 tester, DS3231/24C32 + 2× SSD1306 as DUTs, EEPROM march tests, RTC drift (ppm), serial-number programming, fault injection, MATLAB operator app | Planned |
| [P3_rf_link](P3_rf_link) | ESP32 SoftAP ↔ PC Wi-Fi link test: PER, RTT, RSSI vs. distance / channel / LOS-NLOS / TX power, log-distance path-loss fit with 95 % CI | Planned |
| [P2_hil_filter](P2_hil_filter) | FIR filter hardware-in-the-loop verification: MATLAB golden reference vs. CMSIS-DSP (float32 vs. Q15), frequency-mask test, DWT cycle count | Planned |
| [P4_ber_evm](P4_ber_evm) | QPSK / 16-QAM BER–Eb/N0 and EVM test bench with impairment injection (CFO, phase noise, IQ imbalance) | Planned |
| [P5_test_framework](P5_test_framework) | `matlab.unittest` framework tying all projects together: central config, simulation/replay mode, one-command HTML report | Planned |

## Engineering standards
- **Firmware:** STM32 HAL + DMA + CMSIS-DSP. Host link = USB CDC (OTG FS) with basic SCPI (`*IDN?`, `CONF:…`, `MEAS:…`) for control and `Header + SequenceID + Payload + CRC16` binary frames for bulk data.
- **Traceability:** every test report records DUT ID (MCU 96-bit UID), firmware version, git commit hash, Vref (DMM-measured and VREFINT-derived), spec limits, test equipment and an automatic PASS/FAIL verdict.
- **Documentation:** each project has a test plan before any measurement and a test report after it — see [`templates/`](templates).

## Repository layout
```
templates/            test plan & test report templates
docs/ROADMAP.md       task codes and status
P<n>_<name>/
  test_plan/          test plan (requirements → test cases → limits)
  firmware/           embedded source (STM32CubeIDE / ESP-IDF)
  matlab/             acquisition, analysis and reporting scripts
  data/               raw and processed measurement data
  report/             generated test reports
```

## Equipment
| Item | Use |
|---|---|
| STM32F407G-DISC1 (STM32F407VGT6) | DUT (P1, P2), tester (P6) |
| ESP32 dev board (WROOM-32 class) | DUT (P3) |
| DS3231 RTC + 24C32 EEPROM module | DUT (P6), ±2 ppm TCXO reference (P1) |
| 2× SSD1306 0.96" I²C OLED | DUTs (P6) |
| Brymen BM805s DMM | DC voltage reference measurements |
| MATLAB (Signal Processing, DSP System, Communications, Instrument Control, Report Generator) | Automation & analysis |
