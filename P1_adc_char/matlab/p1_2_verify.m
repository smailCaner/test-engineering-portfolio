%% P1.2 verification — adc_acquire and its helpers
% Part A runs without hardware (decoder + CRC unit tests).
% Part B needs the DUT: PA4 -> PC1 jumper, both USB cables connected.

clear; clc;
PORT  = "COM5";
NRUNS = 50;                 % 50 records = 1.6 M samples -> loss-rate statistics
N     = 32768;

R = table('Size', [0 4], 'VariableTypes', {'string','string','string','logical'}, ...
          'VariableNames', {'Check','Measured','Limit','Pass'});
add = @(R, c, m, l, ok) [R; {string(c), string(m), string(l), logical(ok)}];

%% A. Offline unit tests ---------------------------------------------------
c = crc16_ccitt(double('123456789'));
R = add(R, "CRC check value", sprintf("0x%04X", c), "0x29B1", c == hex2dec('29B1'));

p1 = uint8(0:19);  p2 = uint8(100:103);
f1 = make_frame(1, 0, p1);  f2 = make_frame(1, 1, p2);  f3 = make_frame(2, 2, uint8(1:16));
bad = f2;  bad(9) = bitxor(bad(9), 255);                 % corrupt one payload byte
stream = [uint8([1 2 3 165]) f1 bad f3];                 % garbage incl. lone 0xA5

% feed in irregular chunks to exercise frame reassembly
cuts = [0 5 11 12 30 numel(stream)];
F = struct('type', {}, 'seq', {}, 'payload', {}, 'crcOk', {});
rest = uint8([]);  skippedTot = 0;
for k = 1:numel(cuts)-1
    [Fk, rest, sk] = frame_decode([rest stream(cuts(k)+1:cuts(k+1))]);
    F = [F Fk]; %#ok<AGROW>
    skippedTot = skippedTot + sk;
end
R = add(R, "Decoder frame count", numel(F), "3", numel(F) == 3);
R = add(R, "Decoder payload/seq", "", "frame 1 intact", numel(F) >= 1 && isequal(F(1).payload, p1) && F(1).seq == 0 && F(1).crcOk);
R = add(R, "Decoder CRC detect",  "", "frame 2 rejected", numel(F) >= 2 && ~F(2).crcOk);
R = add(R, "Decoder resync",      skippedTot, "4 bytes", skippedTot == 4 && isempty(rest));

%% B. Hardware tests -------------------------------------------------------
dut = dut_open(PORT);
fprintf("DUT : %s\nVDDA: %.4f V\n", dut.idn, dut.vdda);
dut_write(dut, "CONF:DAC:SINE 500000,1000,7,1800,2048");

t = zeros(1, NRUNS);  att = zeros(1, NRUNS);  ok = false(1, NRUNS);  mu = zeros(1, NRUNS);
for k = 1:NRUNS
    a = adc_acquire(dut, N, SampleRate=100e3, Save=(k == 1), Tag="p1_2_verify");
    if k == 1, first = a; end
    t(k) = a.integrity.transfer_s;  att(k) = a.integrity.attempts;
    ok(k) = a.integrity.ok;          mu(k) = mean(double(a.codes));
end
sampling = N / first.fs;
R = add(R, "Runs OK",               sprintf("%d/%d", sum(ok), NRUNS), sprintf("%d/%d", NRUNS, NRUNS), all(ok));
R = add(R, "Retries needed",        sprintf("%d (%d frames sent)", sum(att - 1), NRUNS*ceil(2*N/1024)), "0", all(att == 1));
R = add(R, "Max time per record",   sprintf("%.0f ms", 1e3*max(t)), sprintf("< %.0f ms", 1e3*(sampling + 0.5)), max(t) < sampling + 0.5);
R = add(R, "Mean code repeatability", sprintf("%.2f codes (std)", std(mu)), "< 2 codes", std(mu) < 2);
R = add(R, "Sample rate [S/s]",     sprintf("%.3f", first.fs), "100000.000", abs(first.fs - 100e3) < 1);

% Saved file round trip: every traceability field must be present
S = load(first.file);  b = S.acq;
need = {b.dut.uid, b.dut.fw, b.test_sw.commit, b.timestamp, b.cal.source};
R = add(R, "Saved file",            first.file, "exists", isfile(first.file));
R = add(R, "Traceability fields",   sprintf("%d/5 set", sum(~cellfun(@(x) strlength(string(x)) == 0, need))), "5/5", all(~cellfun(@(x) strlength(string(x)) == 0, need)));
R = add(R, "Data round trip",       "", "codes identical", isequal(b.codes, first.codes));
R = add(R, "Volts range [V]",       sprintf("%.3f..%.3f", min(b.volts), max(b.volts)), sprintf("0..%.3f", dut.vdda), min(b.volts) >= 0 && max(b.volts) <= dut.vdda);
fprintf("Test SW commit: %s%s\n", b.test_sw.commit, string(ifelse(b.test_sw.dirty, " (dirty)", "")));

disp(R);
if all(R.Pass), fprintf("\n>>> P1.2 VERIFY: PASS\n");
else,           fprintf("\n>>> P1.2 VERIFY: FAIL (%d)\n", sum(~R.Pass)); end
clear dut

%% ------------------------------------------------------------------------
function fr = make_frame(type, seq, payload)
    payload = uint8(payload(:)');
    len = numel(payload);
    body = [uint8(type) typecast(uint16(seq), 'uint8') typecast(uint16(len), 'uint8') payload];
    fr = [uint8([165 90]) body typecast(uint16(crc16_ccitt(body)), 'uint8')];
end

function out = ifelse(c, a, b)
    if c, out = a; else, out = b; end
end
