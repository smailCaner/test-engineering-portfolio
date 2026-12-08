# P1 — Deviations & open issues

| ID | Date | Test | Observation | Status |
|---|---|---|---|---|
| DEV-01 | 2026-12-09 | P1.2 `p1_2_verify` | First acquisition lost exactly one 1024-byte frame (seq gap, no CRC error, firmware status OK). Root cause: host decoded frames inside the read loop and fell behind on the JIT-cold first call. Fix: drain-then-decode reader, frames placed by sequence number. Re-test: 50 × 32 k records, 1600 frames, 0 retries. | Closed |
| DEV-02 | 2026-12-09 | P1.3 `clock_accuracy` | HSE vs DS3231 = **+72.00 ppm** (U = 2.32 ppm, k = 2, n = 301, 25.25 °C). FAIL against the provisional ±50 ppm limit. The ±50 ppm limit was an assumption (typical crystal), not derived from a requirement. A two-clock comparison cannot attribute the error: the DS3231 on low-cost modules may not meet its ±2 ppm datasheet value. Action: independent third reference (SNTP/UTC, `clock_ntp_crosscheck.m`), then set a requirement-derived limit. | Open |
