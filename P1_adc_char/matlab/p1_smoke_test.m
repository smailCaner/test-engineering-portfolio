%% P1.1 smoke test — STM32F407 ADC DUT firmware
% Verifies: SCPI link, identification, VDDA, error queue, DAC sine stimulus,
% binary block transfer (CRC16, sequence), and a basic loopback sanity check.
%
% Wiring: jumper PA4 (DAC_OUT1) -> PC1 (ADC1_IN11). Both USB cables connected.
% Usage : edit PORT below, then run.  Result: PASS/FAIL table in the Command Window.

clear; clc;
PORT   = "COM5";
N      = 8192;        % samples
FS     = 100000;      % ADC sample rate [S/s]
DAC    = struct('upd', 500000, 'npts', 1000, 'cycles', 7, 'amp', 1800, 'offset', 2048);

s = serialport(PORT, 115200, "Timeout", 5);   % baud rate is ignored by USB CDC
configureTerminator(s, "LF");
flush(s);
q = @(cmd) strtrim(writeread(s, cmd));

results = table('Size', [0 4], 'VariableTypes', {'string','string','string','logical'}, ...
                'VariableNames', {'Check','Measured','Limit','Pass'});
addr = @(t, name, meas, lim, ok) [t; {string(name), string(meas), string(lim), logical(ok)}];

%% 1. Identification
writeline(s, "*CLS");
idn = q("*IDN?");
fprintf("IDN : %s\n", idn);
parts = split(idn, ",");
results = addr(results, "IDN model", parts(2), "P1-ADC-DUT", numel(parts) == 4 && parts(2) == "P1-ADC-DUT");
uid = q("SYST:UID?");
results = addr(results, "UID length", strlength(uid), "24 hex", strlength(uid) == 24);
tclk = str2double(q("SYST:TCLK?"));
results = addr(results, "Timer clock [Hz]", tclk, "84000000", tclk == 84e6);

%% 2. VDDA from VREFINT
v = str2double(split(q("MEAS:VREF?"), ","));
fprintf("VDDA: %.4f V (VREFINT_CAL=%d, raw mean=%.3f)\n", v(1), v(2), v(3));
results = addr(results, "VDDA [V]", sprintf("%.4f", v(1)), "2.85 .. 3.15", v(1) > 2.85 && v(1) < 3.15);

%% 3. Error queue must reject bad commands
writeline(s, "FOO:BAR");
e = q("SYST:ERR?");
results = addr(results, "Error queue", e, "-113,...", startsWith(e, "-113"));

%% 4. Configure stimulus and sample rate
writeline(s, sprintf("CONF:SRAT %d", FS));
writeline(s, sprintf("CONF:DAC:SINE %d,%d,%d,%d,%d", DAC.upd, DAC.npts, DAC.cycles, DAC.amp, DAC.offset));
fs_act  = str2double(q("CONF:SRAT?"));
dacq    = split(q("CONF:DAC?"), ",");
upd_act = str2double(dacq(2));
f_sig   = upd_act * DAC.cycles / DAC.npts;
e = q("SYST:ERR?");
results = addr(results, "Config errors", e, "0,""No error""", startsWith(e, "0,"));
fprintf("fs = %.3f S/s, DAC update = %.3f S/s, f_sig = %.3f Hz\n", fs_act, upd_act, f_sig);
pause(0.05);                                   % DAC output settles

%% 5. Binary acquisition
t0 = tic;
[x, info] = read_acq(s, N);
t_acq = toc(t0);
fprintf("ACQ : %d samples, %d frames, %.1f ms (%.0f kB/s incl. sampling)\n", ...
        numel(x), info.frames, 1e3*t_acq, 2*N/t_acq/1e3);
results = addr(results, "ACQ status",       info.status,   "0", info.status == 0);
results = addr(results, "Samples received", numel(x),      N,   numel(x) == N);
results = addr(results, "CRC errors",       info.crcErr,   "0", info.crcErr == 0);
results = addr(results, "Sequence errors",  info.seqErr,   "0", info.seqErr == 0);
e = q("SYST:ERR?");
results = addr(results, "Post-ACQ errors",  e, "0,""No error""", startsWith(e, "0,"));

%% 6. Loopback sanity (not a characterization — see P1.4)
xd   = double(x(:));
w    = blackmanharris(N);
X    = abs(fft((xd - mean(xd)) .* w));
[~, k] = max(X(2:N/2)); k = k + 1;
% parabolic interpolation of the peak bin
a = X(k-1); b = X(k); c = X(k+1);
f_est = (k - 1 + 0.5*(a - c)/(a - 2*b + c)) * fs_act / N;
amp_est = (max(xd) - min(xd)) / 2;
results = addr(results, "Signal freq [Hz]", sprintf("%.2f", f_est), sprintf("%.2f ±0.5%%", f_sig), abs(f_est/f_sig - 1) < 0.005);
results = addr(results, "Amplitude [codes]", sprintf("%.1f", amp_est), "1800 ±10%", abs(amp_est/DAC.amp - 1) < 0.10);
results = addr(results, "Mean [codes]",      sprintf("%.1f", mean(xd)), "2048 ±50", abs(mean(xd) - DAC.offset) < 50);
results = addr(results, "No clipping",       sprintf("%d..%d", min(x), max(x)), "1..4094", min(x) > 0 && max(x) < 4095);

%% Report
disp(results);
if all(results.Pass)
    fprintf("\n>>> SMOKE TEST: PASS\n");
else
    fprintf("\n>>> SMOKE TEST: FAIL (%d check(s))\n", sum(~results.Pass));
end

figure('Name', 'P1.1 smoke test');
subplot(2,1,1); plot((0:399)/fs_act*1e3, xd(1:400), '.-'); grid on;
xlabel('t [ms]'); ylabel('code'); title(sprintf('ADC loopback, f_{sig} = %.1f Hz', f_sig));
subplot(2,1,2); f = (0:N/2-1)*fs_act/N;
plot(f/1e3, 20*log10(X(1:N/2)/max(X) + eps)); grid on; ylim([-140 5]);
xlabel('f [kHz]'); ylabel('dBFS (rel.)'); title('Spectrum (Blackman-Harris)');

%% ------------------------------------------------------------------------
function [x, info] = read_acq(s, n)
% Sends MEAS:ACQ? and decodes FRAME_ADC_DATA frames until FRAME_ACQ_END.
    writeline(s, sprintf("MEAS:ACQ? %d", n));
    x = zeros(1, n, 'uint16');
    got = 0; expSeq = 0;
    info = struct('frames', 0, 'crcErr', 0, 'seqErr', 0, 'status', NaN, 'n', 0, 'arr', NaN);
    while true
        [type, seq, payload, crcOk] = read_frame(s);
        if ~crcOk
            info.crcErr = info.crcErr + 1;
        end
        if type == 1
            if seq ~= expSeq, info.seqErr = info.seqErr + 1; end
            expSeq = mod(seq + 1, 65536);
            v = typecast(uint8(payload), 'uint16');
            m = min(numel(v), n - got);
            x(got+1:got+m) = v(1:m);
            got = got + m;
            info.frames = info.frames + 1;
        elseif type == 2
            p = typecast(uint8(payload), 'uint32');
            info.n = double(p(1)); info.arr = double(p(2));
            info.status = double(p(3));
            if double(p(4)) ~= info.frames, info.seqErr = info.seqErr + 1; end
            break;
        else
            error('Unknown frame type %d', type);
        end
    end
    x = x(1:got);
end

function [type, seq, payload, crcOk] = read_frame(s)
% Frame: A5 5A | type u8 | seq u16 | len u16 | payload | crc16 (CCITT-FALSE over type..payload)
    b = read(s, 2, 'uint8');
    while ~(b(1) == 165 && b(2) == 90)             % resync
        b = [b(2) read(s, 1, 'uint8')];
    end
    h       = read(s, 5, 'uint8');
    type    = h(1);
    seq     = h(2) + 256*h(3);
    len     = h(4) + 256*h(5);
    payload = [];
    if len > 0, payload = read(s, len, 'uint8'); end
    c       = read(s, 2, 'uint8');
    crcOk   = crc16_ccitt([h payload]) == (c(1) + 256*c(2));
end

function crc = crc16_ccitt(bytes)
% CRC-16/CCITT-FALSE, table driven. crc16_ccitt(double('123456789')) == 0x29B1
    persistent T
    if isempty(T)
        T = zeros(1, 256);
        for i = 0:255
            c = bitshift(i, 8);
            for k = 1:8
                if bitand(c, 32768), c = bitxor(bitand(bitshift(c, 1), 65535), 4129);
                else,                c = bitand(bitshift(c, 1), 65535); end
            end
            T(i+1) = c;
        end
    end
    crc = 65535;
    for b = double(bytes(:)')
        crc = bitxor(bitand(bitshift(crc, 8), 65535), T(bitxor(bitshift(crc, -8), b) + 1));
    end
end
