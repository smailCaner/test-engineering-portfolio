/**
 * @file    fw_version.h
 * @brief   Firmware identification reported by *IDN?.
 *          Bump FW_VERSION on every firmware change that affects measurements.
 *          The host test software records the repository git hash separately.
 */
#ifndef FW_VERSION_H
#define FW_VERSION_H

#define FW_VENDOR   "TEST-PORTFOLIO"
#define FW_MODEL    "P1-ADC-DUT"
#define FW_VERSION  "1.1.0"
#define FW_BUILD    __DATE__ " " __TIME__

#endif /* FW_VERSION_H */
