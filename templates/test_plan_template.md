# Test Plan — <Project name>

| Field | Value |
|---|---|
| Document ID | TP-<Pn>-<nnn> |
| Revision | A |
| Date | YYYY-MM-DD |
| Author | |
| Status | Draft / Reviewed / Released |

## 1. Purpose & scope
What is being verified and why. What is explicitly **out of scope**.

## 2. Device under test (DUT)
| Field | Value |
|---|---|
| Part / board | |
| Unique ID source | e.g. MCU 96-bit UID @ 0x1FFF7A10 |
| Firmware | name, version, build (git hash) |
| Configuration | clocks, Vref, sample rate, gain, … |

## 3. References
Datasheets, reference manuals, standards (e.g. IEEE 1241 for ADC tests), application notes.

## 4. Requirements
| Req ID | Requirement | Source |
|---|---|---|
| R-01 | | datasheet §x.y / derived |

## 5. Test equipment
| Equipment | Model | Function | Accuracy / resolution | Calibration status |
|---|---|---|---|---|
| DMM | Brymen BM805s | DC voltage reference | per datasheet, range used | not calibrated (state assumption) |
| Host PC | | automation | — | — |

## 6. Test setup
Block diagram, pin connections, cabling, grounding, environment (room temperature, supply).

## 7. Test cases
| TC ID | Req ID | Objective | Method / stimulus | Measured quantity | Lower limit | Upper limit | Unit |
|---|---|---|---|---|---|---|---|
| TC-01 | R-01 | | | | | | |

## 8. Pass / fail criteria
- A test case PASSes when every measured value is within [lower, upper] limits.
- The DUT PASSes when all mandatory test cases PASS.
- Rules for retest, invalid measurements (e.g. CRC error, missing frames) and aborts.

## 9. Measurement uncertainty
Main uncertainty sources and how limits account for them (guard bands).

## 10. Data & reporting
File naming, raw data location (`data/`), report location (`report/`), required report fields (see `test_report_template.md`).

## 11. Risks & limitations
Known limitations of the setup and their effect on results.

## 12. Traceability matrix
| Req ID | Test cases | Covered |
|---|---|---|
| R-01 | TC-01 | ✔ |
