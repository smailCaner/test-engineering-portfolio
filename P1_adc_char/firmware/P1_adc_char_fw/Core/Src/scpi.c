/**
 * @file    scpi.c
 * @brief   Minimal SCPI interpreter. Command list: see scpi.h.
 *          newlib-nano printf has no float/long long support, so all numbers
 *          are formatted with 32-bit integer arithmetic.
 */
#include "scpi.h"
#include "daq.h"
#include "clkref.h"
#include <stdio.h>
#include "frame.h"
#include "usb_io.h"
#include "fw_version.h"
#include <ctype.h>
#include <stdlib.h>
#include <string.h>

/* ------------------------------ error queue ------------------------------ */
#define ERRQ_LEN 8u

typedef struct { int code; const char *msg; } scpi_err_t;

static scpi_err_t errq[ERRQ_LEN];
static uint32_t   errq_head = 0, errq_count = 0;

void scpi_push_error(int code, const char *msg)
{
    if (errq_count == ERRQ_LEN)
    {
        /* SCPI: on overflow the newest entry is replaced by -350 */
        errq[(errq_head + ERRQ_LEN - 1u) % ERRQ_LEN] = (scpi_err_t){ -350, "Queue overflow" };
        return;
    }
    errq[(errq_head + errq_count) % ERRQ_LEN] = (scpi_err_t){ code, msg };
    errq_count++;
}

int scpi_error_pending(void)
{
    return errq_count != 0u;
}

static void errq_clear(void)
{
    errq_head = 0;
    errq_count = 0;
}

static void push_daq_error(int st)
{
    switch (st)
    {
    case DAQ_ERR_RANGE:   scpi_push_error(-222, "Data out of range"); break;
    case DAQ_ERR_TIMEOUT: scpi_push_error(-240, "Hardware error; acquisition timeout"); break;
    case DAQ_ERR_HAL:     scpi_push_error(-240, "Hardware error; HAL failure"); break;
    default:              scpi_push_error(-200, "Execution error"); break;
    }
}

/* ------------------------------ formatting ------------------------------- */
/* Prints num/den rounded to 'dec' decimals (0, 3 or 4) without float/long long printf. */
static void print_ratio(uint32_t num, uint32_t den, int dec)
{
    uint64_t scale = 1;
    for (int i = 0; i < dec; i++) { scale *= 10u; }
    uint64_t v = ((uint64_t)num * scale + den / 2u) / den;
    uint32_t ip = (uint32_t)(v / scale);
    uint32_t fp = (uint32_t)(v % scale);
    if (dec == 3)      { usb_io_printf("%lu.%03lu", (unsigned long)ip, (unsigned long)fp); }
    else if (dec == 4) { usb_io_printf("%lu.%04lu", (unsigned long)ip, (unsigned long)fp); }
    else               { usb_io_printf("%lu", (unsigned long)ip); }
}

/* ------------------------------ parsing ---------------------------------- */
typedef struct { const char *shortf; const char *longf; } mnemonic_t;

static const mnemonic_t mnemonics[] = {
    { "SYST", "SYSTEM"    }, { "ERR",  "ERROR"   }, { "CONF", "CONFIGURE" },
    { "MEAS", "MEASURE"   }, { "SRAT", "SRATE"   }, { "ACQ",  "ACQUIRE"   },
    { "TCLK", "TCLOCK"    },
};

/* Upper-cases and converts long-form mnemonics to short form, in place. */
static void normalize_header(char *hdr)
{
    for (char *p = hdr; *p; p++) { *p = (char)toupper((unsigned char)*p); }

    char out[USB_IO_LINE_MAX];
    size_t o = 0;
    char *tok = hdr;
    while (tok && *tok)
    {
        char *sep = strchr(tok, ':');
        size_t len = sep ? (size_t)(sep - tok) : strlen(tok);
        int has_q = (len > 0u) && (tok[len - 1u] == '?');
        size_t base = has_q ? len - 1u : len;
        const char *rep = NULL;
        for (size_t i = 0; i < sizeof(mnemonics) / sizeof(mnemonics[0]); i++)
        {
            size_t ll = strlen(mnemonics[i].longf);
            if ((base == ll) && (strncmp(tok, mnemonics[i].longf, ll) == 0))
            {
                rep = mnemonics[i].shortf;
                break;
            }
        }
        const char *src = rep ? rep : tok;
        size_t      cl  = rep ? strlen(rep) : base;
        if (o + cl + 2u >= sizeof(out)) { break; }
        memcpy(&out[o], src, cl); o += cl;
        if (has_q) { out[o++] = '?'; }
        if (sep)   { out[o++] = ':'; tok = sep + 1; }
        else       { tok = NULL; }
    }
    out[o] = '\0';
    strcpy(hdr, out);
}

/* Parses up to max comma-separated unsigned integers. Returns count or -1 on syntax error. */
static int parse_uints(const char *args, uint32_t *vals, int max)
{
    int n = 0;
    const char *p = args;
    while (p && *p)
    {
        while (*p == ' ') { p++; }
        if (*p == '\0') { break; }
        if (n >= max) { return -1; }
        char *end;
        unsigned long v = strtoul(p, &end, 10);
        if (end == p) { return -1; }
        vals[n++] = (uint32_t)v;
        p = end;
        while (*p == ' ') { p++; }
        if (*p == ',') { p++; }
        else if (*p != '\0') { return -1; }
    }
    return n;
}

static int need_args(const char *args, uint32_t *vals, int count)
{
    int n = parse_uints(args, vals, count);
    if (n < 0)      { scpi_push_error(-104, "Data type error"); return 0; }
    if (n < count)  { scpi_push_error(-109, "Missing parameter"); return 0; }
    return 1;
}

/* ------------------------------ commands --------------------------------- */
static void print_uid(void)
{
    uint32_t uid[3];
    daq_read_uid(uid);
    usb_io_printf("%08lX%08lX%08lX", (unsigned long)uid[2], (unsigned long)uid[1],
                  (unsigned long)uid[0]);
}

static void cmd_idn(void)
{
    usb_io_printf("%s,%s,", FW_VENDOR, FW_MODEL);
    print_uid();
    usb_io_printf(",%s (%s)\n", FW_VERSION, FW_BUILD);
}

static void cmd_rst(void)
{
    (void)daq_set_srate_hz(100000u);
    (void)daq_dac_dc(2048u);
    errq_clear();
}

static void cmd_err(void)
{
    if (errq_count == 0u)
    {
        usb_io_printf("0,\"No error\"\n");
        return;
    }
    scpi_err_t e = errq[errq_head];
    errq_head = (errq_head + 1u) % ERRQ_LEN;
    errq_count--;
    usb_io_printf("%d,\"%s\"\n", e.code, e.msg);
}

static void cmd_srate_q(void)
{
    print_ratio(daq_timer_clock_hz(), daq_get_tim3_arr() + 1u, 3);
    usb_io_printf("\n");
}

static void cmd_dac_q(void)
{
    const dac_cfg_t *c = daq_dac_get_cfg();
    static const char *names[] = { "OFF", "SINE", "DC" };
    usb_io_printf("%s,", names[c->mode]);
    if (c->mode == DAC_MODE_OFF)
    {
        usb_io_printf("0.000");
    }
    else
    {
        print_ratio(daq_timer_clock_hz(), c->tim6_arr + 1u, 3);
    }
    usb_io_printf(",%lu,%lu,%lu,%lu,%lu\n", (unsigned long)c->tim6_arr, (unsigned long)c->npts,
                  (unsigned long)c->cycles, (unsigned long)c->amp, (unsigned long)c->offset);
}

static void cmd_vref_q(void)
{
    uint32_t vdda_uv, raw_x64;
    uint16_t cal;
    int st = daq_measure_vdda(&vdda_uv, &raw_x64, &cal);
    if (st != DAQ_OK)
    {
        push_daq_error(st);
        usb_io_printf("NAN,0,NAN\n");
        return;
    }
    print_ratio(vdda_uv, 1000000u, 4);           /* volts */
    usb_io_printf(",%u,", (unsigned)cal);
    print_ratio(raw_x64, 64u, 3);                /* mean raw code */
    usb_io_printf("\n");
}

static void push_clk_error(int e)
{
    switch (e)
    {
    case CLKREF_ERR_NACK:    scpi_push_error(-240, "Hardware error; DS3231 NACK (check wiring)"); break;
    case CLKREF_ERR_TIMEOUT: scpi_push_error(-240, "Hardware error; I2C timeout"); break;
    case CLKREF_ERR_BUS:     scpi_push_error(-240, "Hardware error; I2C bus error"); break;
    default:                 scpi_push_error(-240, "Hardware error; I2C busy"); break;
    }
}

static void cmd_clk_ref_q(void)
{
    clkref_status_t st;
    int e = clkref_ref_status(&st);
    if (e)
    {
        push_clk_error(e);
        usb_io_printf("0,0,0,0\n");
        return;
    }
    usb_io_printf("%u,%u,%d,%ld\n", (unsigned)st.ctrl, (unsigned)st.status, (int)st.aging,
                  (long)st.temp_c100);
}

/* CLK:DATA? <start>,<count>  -> up to 20 periods, comma separated, one line */
static void cmd_clk_data_q(const char *args)
{
    uint32_t v[2];
    char line[240];
    size_t o = 0;
    if (!need_args(args, v, 2)) { usb_io_printf("\n"); return; }
    if (v[1] > 20u)             { scpi_push_error(-222, "Data out of range"); usb_io_printf("\n"); return; }
    uint32_t n = clkref_count();
    for (uint32_t i = 0; i < v[1] && (v[0] + i) < n; i++)
    {
        o += (size_t)snprintf(&line[o], sizeof(line) - o, "%s%lu", (i ? "," : ""),
                              (unsigned long)clkref_period(v[0] + i));
    }
    line[o++] = '\n';
    (void)usb_io_write((const uint8_t *)line, (uint32_t)o);
}

static void put_u32le(uint8_t *p, uint32_t v)
{
    p[0] = (uint8_t)v; p[1] = (uint8_t)(v >> 8); p[2] = (uint8_t)(v >> 16); p[3] = (uint8_t)(v >> 24);
}

/* Always terminates with an ACQ_END frame so the host never blocks. */
static void cmd_acq_q(const char *args)
{
    uint32_t n = 0;
    int st = DAQ_OK;
    uint32_t status = 0, nframes = 0;

    if (!need_args(args, &n, 1))
    {
        status = 1;
    }
    else
    {
        st = daq_acquire(n);
        if (st != DAQ_OK)
        {
            push_daq_error(st);
            status = (st == DAQ_ERR_RANGE) ? 1u : (st == DAQ_ERR_TIMEOUT) ? 2u : 3u;
        }
    }

    if (status == 0u)
    {
        const uint8_t *p = (const uint8_t *)daq_buffer();
        uint32_t bytes = 2u * n;
        uint16_t seq = 0;
        while (bytes > 0u)
        {
            uint16_t len = (bytes > FRAME_MAX_PAYLOAD) ? (uint16_t)FRAME_MAX_PAYLOAD : (uint16_t)bytes;
            if (frame_send(FRAME_ADC_DATA, seq, p, len) != 0)
            {
                scpi_push_error(-240, "Hardware error; USB transmit");
                status = 4u;
                break;
            }
            p += len; bytes -= len; seq++; nframes++;
        }
    }

    uint8_t end[16];
    put_u32le(&end[0],  (status == 0u) ? n : 0u);
    put_u32le(&end[4],  daq_get_tim3_arr());
    put_u32le(&end[8],  status);
    put_u32le(&end[12], nframes);
    (void)frame_send(FRAME_ACQ_END, (uint16_t)nframes, end, sizeof(end));
}

/* ------------------------------ dispatcher ------------------------------- */
void scpi_init(void)
{
    errq_clear();
}

void scpi_execute(char *line)
{
    while (*line == ' ') { line++; }
    if (*line == '\0') { return; }

    char *args = strchr(line, ' ');
    if (args) { *args++ = '\0'; } else { args = ""; }
    normalize_header(line);
    uint32_t v[5];

    if      (strcmp(line, "*IDN?") == 0)          { cmd_idn(); }
    else if (strcmp(line, "*RST") == 0)           { cmd_rst(); }
    else if (strcmp(line, "*CLS") == 0)           { errq_clear(); }
    else if (strcmp(line, "*OPC?") == 0)          { usb_io_printf("1\n"); }
    else if (strcmp(line, "SYST:ERR?") == 0)      { cmd_err(); }
    else if (strcmp(line, "SYST:UID?") == 0)      { print_uid(); usb_io_printf("\n"); }
    else if (strcmp(line, "SYST:TCLK?") == 0)     { usb_io_printf("%lu\n", (unsigned long)daq_timer_clock_hz()); }
    else if (strcmp(line, "CONF:SRAT") == 0)
    {
        if (need_args(args, v, 1))
        {
            int st = daq_set_srate_hz(v[0]);
            if (st != DAQ_OK) { push_daq_error(st); }
        }
    }
    else if (strcmp(line, "CONF:SRAT?") == 0)     { cmd_srate_q(); }
    else if (strcmp(line, "CONF:SRAT:ARR?") == 0) { usb_io_printf("%lu\n", (unsigned long)daq_get_tim3_arr()); }
    else if (strcmp(line, "CONF:DAC:SINE") == 0)
    {
        if (need_args(args, v, 5))
        {
            int st = daq_dac_sine(v[0], v[1], v[2], v[3], v[4]);
            if (st != DAQ_OK) { push_daq_error(st); }
        }
    }
    else if (strcmp(line, "CONF:DAC:DC") == 0)
    {
        if (need_args(args, v, 1))
        {
            int st = daq_dac_dc(v[0]);
            if (st != DAQ_OK) { push_daq_error(st); }
        }
    }
    else if (strcmp(line, "CONF:DAC:OFF") == 0)   { daq_dac_off(); }
    else if (strcmp(line, "CONF:DAC?") == 0)      { cmd_dac_q(); }
    else if (strcmp(line, "MEAS:VREF?") == 0)     { cmd_vref_q(); }
    else if (strcmp(line, "MEAS:ACQ?") == 0)      { cmd_acq_q(args); }
    else if (strcmp(line, "CLK:REF:INIT") == 0)
    {
        uint8_t osf = 0;
        int e = clkref_ref_init(&osf);
        if (e) { push_clk_error(e); }
    }
    else if (strcmp(line, "CLK:REF?") == 0)       { cmd_clk_ref_q(); }
    else if (strcmp(line, "CLK:START") == 0)      { clkref_start(); }
    else if (strcmp(line, "CLK:STOP") == 0)       { clkref_stop(); }
    else if (strcmp(line, "CLK:COUNT?") == 0)
    {
        usb_io_printf("%lu,%lu,%d\n", (unsigned long)clkref_count(),
                      (unsigned long)clkref_overcaptures(), clkref_running());
    }
    else if (strcmp(line, "CLK:DATA?") == 0)      { cmd_clk_data_q(args); }
    else if (strcmp(line, "CLK:DIAG?") == 0)
    {
        clkref_diag_t d;
        clkref_diag(&d);
        usb_io_printf("pa15=%lu,moder=%lu,af=%lu,tim2en=%lu,cr1=0x%lX,ccmr1=0x%lX,ccer=0x%lX,"
                      "dier=0x%lX,sr=0x%lX,cnt=%lu,nvic=%lu,irq=%lu\n",
                      d.pa15_level, d.moder15, d.afr15, d.tim2_en, d.cr1, d.ccmr1, d.ccer,
                      d.dier, d.sr, d.cnt, d.nvic_en, d.irq_count);
    }
    else
    {
        scpi_push_error(-113, "Undefined header");
    }
}
