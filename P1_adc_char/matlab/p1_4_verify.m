%% P1.4 verification — adc_dynamic_test
% Part A: the algorithm against synthetic signals with known answers (no hardware).
% Part B: 10 coherent records from the DUT (DAC->ADC loopback), mean ± std.
% Wiring: PA4 -> PC1.

clear; clc;
PORT  = "auto";
NREC  = 10;
AMP   = 1800;  OFFSET = 2048;

R = table('Size', [0 4], 'VariableTypes', {'string','string','string','logical'}, ...
          'VariableNames', {'Check','Measured','Limit','Pass'});
add = @(R, c, m, l, ok) [R; {string(c), string(m), string(l), logical(ok)}];

%% A. Known-answer tests ---------------------------------------------------
N = 32768;  M = 819;  n = (0:N-1)';  ph = 0.3;
s = @(m, a) a * sin(2*pi*m*n/N + ph);

% A1: ideal 12-bit quantizer -> SINAD = 6.02*12 + 1.76 + 20log10(1800/2048)
r = adc_dynamic_test(round(OFFSET + s(M, AMP)), 100e3, M=M);
exp1 = 6.02*12 + 1.76 + 20*log10(AMP/2048);
R = add(R, "A1 ideal quantizer SINAD", sprintf("%.2f dB", r.sinad_db), sprintf("%.2f ±0.3", exp1), abs(r.sinad_db - exp1) < 0.3);
R = add(R, "A1 ENOB_FS",               sprintf("%.3f bit", r.enob_fs), "12.00 ±0.05", abs(r.enob_fs - 12) < 0.05);

% A2: injected H2 = -60 dBc, H3 = -70 dBc -> THD = -59.59 dBc, SFDR = 60 dBc
x = OFFSET + s(M, AMP) + AMP*1e-3*sin(2*pi*2*M*n/N) + AMP*10^(-70/20)*sin(2*pi*3*M*n/N);
r = adc_dynamic_test(round(x), 100e3, M=M);
R = add(R, "A2 THD",  sprintf("%.2f dBc", r.thd_dbc),  "-59.59 ±0.1", abs(r.thd_dbc + 59.59) < 0.1);
R = add(R, "A2 SFDR", sprintf("%.2f dBc", r.sfdr_dbc), "60.00 ±0.1",  abs(r.sfdr_dbc - 60) < 0.1);

% A3: harmonic aliasing — fin near fs/2, H2 folds back to bin N - 2M
Ma = 15001;
x = OFFSET + s(Ma, AMP) + AMP*1e-3*sin(2*pi*2*Ma*n/N);
r = adc_dynamic_test(round(x), 100e3, M=Ma);
R = add(R, "A3 aliased H2 bin", r.harmonics.bin(1), sprintf("%d", N - 2*Ma), r.harmonics.bin(1) == N - 2*Ma && abs(r.harmonics.dBc(1) + 60) < 0.2);

% A4: white noise sigma = 2 codes -> SNR = 10log10((A^2/2) / (sigma^2 + 1/12))
rng(1);
r = adc_dynamic_test(round(OFFSET + s(M, AMP) + 2*randn(N, 1)), 100e3, M=M);
exp4 = 10*log10((AMP^2/2) / (4 + 1/12));
R = add(R, "A4 SNR with noise", sprintf("%.2f dB", r.snr_db), sprintf("%.2f ±0.3", exp4), abs(r.snr_db - exp4) < 0.3);

% A5: non-coherent record + Blackman-Harris must agree with A1
r = adc_dynamic_test(round(OFFSET + s(819.37, AMP)), 100e3, Window="bh");
R = add(R, "A5 BH window SINAD", sprintf("%.2f dB", r.sinad_db), sprintf("%.2f ±0.5", exp1), abs(r.sinad_db - exp1) < 0.5);

%% B. Hardware: DAC -> ADC loopback ----------------------------------------
plan = coherent_plan(N, 100e3, 2.5e3);
dut  = dut_open(PORT);
fprintf("DUT : %s\n", dut.idn);
apply_plan(dut, plan, AMP, OFFSET);

names = ["amp_dbfs" "snr_db" "sinad_db" "thd_dbc" "sfdr_dbc" "enob" "enob_fs" "noise_rms_codes"];
V = zeros(NREC, numel(names));
for k = 1:NREC
    a  = adc_acquire(dut, N, Save=(k == 1), Tag="dynamic");
    rk = adc_dynamic_test(a.codes, a.fs, M=plan.M, Plot=(k == 1), Title="DAC→ADC loopback");
    if k == 1, r1 = rk; end
    V(k, :) = cellfun(@(f) rk.(f), cellstr(names));
end
clear dut

S = array2table([mean(V); std(V); min(V); max(V)], 'VariableNames', cellstr(names), ...
                'RowNames', {'mean', 'std', 'min', 'max'});
fprintf("\n=== Dynamic performance, %d records, fin = %.3f Hz, fs = %.0f S/s ===\n", NREC, r1.fin, r1.fs);
disp(S);
fprintf("Harmonics (record 1):\n");  disp(r1.harmonics(1:5, :));
fprintf("Largest spurs (record 1):\n"); disp(r1.spurs);

R = add(R, "B fundamental bin", r1.M, sprintf("%d", plan.M), r1.M == plan.M);
R = add(R, "B amplitude",       sprintf("%.2f dBFS", mean(V(:,1))), "-1.1 ±0.5", abs(mean(V(:,1)) + 1.12) < 0.5);
R = add(R, "B SINAD repeatability", sprintf("%.3f dB (std)", std(V(:,3))), "< 0.3 dB", std(V(:,3)) < 0.3);

res.summary = S;  res.records = array2table(V, 'VariableNames', cellstr(names));
res.first = rmfield(r1, {'f', 'P_dbfs'});  res.plan = plan;  res.test_sw = repo_info();
save(fullfile(fileparts(mfilename('fullpath')), '..', 'data', 'p1_4_dynamic.mat'), 'res');

disp(R);
if all(R.Pass), fprintf("\n>>> P1.4 VERIFY: PASS\n");
else,           fprintf("\n>>> P1.4 VERIFY: FAIL (%d)\n", sum(~R.Pass)); end
