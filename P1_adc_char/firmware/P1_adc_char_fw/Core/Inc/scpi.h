/**
 * @file    scpi.h
 * @brief   Minimal SCPI command interpreter (one command per line, LF terminated).
 *
 * Headers are case-insensitive and accept SCPI short or long form
 * (e.g. CONF:SRAT == CONFigure:SRATe). Set commands return nothing; use SYST:ERR?.
 *
 *  *IDN?                         -> vendor,model,uid,version (build)
 *  *RST                          reset to defaults (fs = 100 kS/s, DAC DC 2048)
 *  *CLS                          clear error queue
 *  *OPC?                         -> 1
 *  SYST:ERR?                     -> <code>,"<message>"   (0,"No error" when empty)
 *  SYST:UID?                     -> 96-bit unique ID, 24 hex digits
 *  SYST:TCLK?                    -> timer clock in Hz (TIM3/TIM6 input clock)
 *  CONF:SRAT <hz>                ADC sample rate (TIM3 ARR rounded)
 *  CONF:SRAT?                    -> actual sample rate in Hz (3 decimals)
 *  CONF:SRAT:ARR?                -> TIM3 ARR
 *  CONF:DAC:SINE <upd_hz>,<npts>,<cycles>,<amp>,<offset>
 *                                sine table: npts points containing 'cycles' periods,
 *                                played at upd_hz -> f_sig = upd_hz_actual*cycles/npts
 *  CONF:DAC:DC <code>            constant output (0..4095)
 *  CONF:DAC:OFF                  stop DAC updates (output holds last value)
 *  CONF:DAC?                     -> mode,upd_hz_actual,tim6_arr,npts,cycles,amp,offset
 *  MEAS:VREF?                    -> vdda_V,vrefint_cal,vrefint_raw_mean
 *  MEAS:ACQ? <n>                 acquire n samples (1..32768); BINARY reply:
 *                                ceil(2n/1024) FRAME_ADC_DATA frames + 1 FRAME_ACQ_END
 *  CLK:REF:INIT                  DS3231: enable 1 Hz SQW, clear OSF
 *  CLK:REF?                      -> ctrl,status,aging,temp_degC_x100
 *  CLK:START / CLK:STOP          start/stop TIM2 period capture of SQW (PA15)
 *  CLK:COUNT?                    -> n_periods,overcaptures,running
 *  CLK:DIAG?                     -> PA15 level, GPIO/TIM2/NVIC registers, ISR count
 *  CLK:DATA? <start>,<count>     -> up to 20 periods (84 MHz ticks per reference second)
 */
#ifndef SCPI_H
#define SCPI_H

#include <stdint.h>

void scpi_init(void);
void scpi_execute(char *line);
void scpi_push_error(int code, const char *msg);
int  scpi_error_pending(void);

#endif /* SCPI_H */
