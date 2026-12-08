%% P1.3 verification — coherent sampling plan + HSE clock accuracy
% Wiring: PA4 -> PC1 (loopback); DS3231 module: VCC->3V, GND->GND,
%         SDA->PB9, SCL->PB6, SQW->PA15.  Firmware >= 1.1.0.
% Runtime: ~6 minutes (clock measurement 300 s).

clear; clc;
PORT     = "auto";
N        = 32768;
AMP      = 1800;  OFFSET = 2048;
CLK_SECS = 300;

R = table('Size', [0 4], 'VariableTypes', {'string','string','string','logical'}, ...
          'VariableNames', {'Check','Measured','Limit','Pass'});
add = @(R, c, m, l, ok) [R; {string(c), string(m), string(l), logical(ok)}];

%% A. Plan (offline) -------------------------------------------------------
plan = coherent_plan(N, 100e3, 2.5e3);
disp(plan);
R = add(R, "M integer, gcd(M,N)=1", sprintf("M = %d", plan.M), "odd", gcd(plan.M, N) == 1);
R = add(R, "fs [S/s]",        sprintf("%.3f", plan.fs),   "100000 ±1%", abs(plan.fs/100e3 - 1) <= 0.01);
R = add(R, "fsig [Hz]",       sprintf("%.3f", plan.fsig), "2500 ±5%",   abs(plan.fsig/2.5e3 - 1) <= 0.05);
R = add(R, "DAC points/cycle", sprintf("%.1f", plan.points_per_cycle), ">= 64", plan.points_per_cycle >= 64);
R = add(R, "DAC rate [S/s]",  sprintf("%.0f", plan.dac_rate), "<= 1e6", plan.dac_rate <= 1e6);

%% B. Coherence on hardware ------------------------------------------------
dut = dut_open(PORT);
fprintf("DUT : %s\n", dut.idn);
R = add(R, "Firmware version", dut.fw, ">= 1.1.0", ~startsWith(dut.fw, "1.0."));

apply_plan(dut, plan, AMP, OFFSET);
acq = adc_acquire(dut, N, Save=true, Tag="coherent");
[Pdb, kpk, leak] = rect_spectrum(acq.codes, plan.M);
R = add(R, "Fundamental bin", kpk, sprintf("%d (= M)", plan.M), kpk == plan.M);
R = add(R, "Leakage M±1..3 [dBc]", sprintf("%.1f", leak), "< -70", leak < -70);

% Negative control: detune the DAC so M is non-integer -> leakage must appear
F = plan.fclk;  a3 = plan.tim3_arr + 1;  a6 = plan.tim6_arr + 1;
for d = 1:10
    Mf = N * plan.cycles * a3 / (plan.npts * (a6 + d));
    if abs(Mf - round(Mf)) > 0.2, break; end
end
bad = plan;  bad.tim6_arr = a6 + d - 1;  bad.dac_cmd_hz = round(F / (a6 + d));
apply_plan(dut, bad, AMP, OFFSET);
acqBad = adc_acquire(dut, N);
[PdbBad, ~, leakBad] = rect_spectrum(acqBad.codes, round(Mf));
R = add(R, "Negative control leakage", sprintf("%.1f dBc (M = %.2f)", leakBad, Mf), "> -40", leakBad > -40);
apply_plan(dut, plan, AMP, OFFSET);

figure('Name', 'P1.3 coherent vs non-coherent (rectangular window)');
f = (0:N/2-1) * plan.bin_hz;
plot(f/1e3, PdbBad, 'Color', [0.85 0.4 0.1]); hold on;
plot(f/1e3, Pdb, 'Color', [0.1 0.45 0.8]); grid on; ylim([-160 5]);
xlim([0 4*plan.fsig/1e3]);
legend(sprintf('non-coherent (M = %.2f)', Mf), sprintf('coherent (M = %d)', plan.M));
xlabel('f [kHz]'); ylabel('dBc'); title('Spectral leakage, no window');

%% C. HSE clock accuracy vs DS3231 ----------------------------------------
ck = clock_accuracy(dut, Duration=CLK_SECS);
R = add(R, "SQW periods captured", ck.n_periods, sprintf(">= %d", CLK_SECS - 2), ck.n_periods >= CLK_SECS - 2);
R = add(R, "Edge glitches",        ck.glitches,  "0", ck.glitches == 0);
R = add(R, "HSE error [ppm]",      sprintf("%+.2f (U = %.2f)", ck.ppm, ck.U_ppm), "|e|+U <= 50", ck.pass);

disp(R);
if all(R.Pass), fprintf("\n>>> P1.3 VERIFY: PASS\n");
else,           fprintf("\n>>> P1.3 VERIFY: FAIL (%d)\n", sum(~R.Pass)); end
clear dut

%% ------------------------------------------------------------------------
function [Pdb, kpk, leakDb] = rect_spectrum(codes, M)
% Rectangular window: with coherent sampling all signal energy is in bin M.
    x  = double(codes(:)) - mean(double(codes));
    N  = numel(x);
    P  = abs(fft(x)).^2;
    P  = P(1:N/2);
    Pdb = 10*log10(P / max(P) + 1e-20);
    [~, i] = max(P(2:end));  kpk = i;            % bin index (0-based)
    nb = M + [-3 -2 -1 1 2 3];
    nb = nb(nb >= 1 & nb < N/2);
    leakDb = 10*log10(max(P(nb + 1)) / P(M + 1));
end
