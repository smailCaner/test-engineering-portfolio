function res = clock_accuracy(dut, opts)
%CLOCK_ACCURACY  Measure the STM32 HSE frequency error against the DS3231 TCXO.
%   res = clock_accuracy(dut, Duration=300)
%
%   The DUT counts 84 MHz timer ticks (HSE x 21 via PLL) in each 1 s period of
%   the DS3231 SQW output.  y_i = P_i / 84e6 - 1 is the fractional frequency
%   error of the HSE relative to the reference.
%
%   Uncertainty (GUM-style, k = 2):
%     u_ref  : DS3231 accuracy +-2 ppm (0..40 degC), rectangular -> 2/sqrt(3)
%     u_stat : std(y) / sqrt(n)
%     u_q    : 1 tick quantisation per period, negligible (0.012 ppm / sqrt(n))
%   PASS when |error| + U <= LimitPpm (guard-banded).
%
%   Note: coherent sampling does NOT depend on this result (ADC and DAC share
%   the same clock); it only matters when frequencies are reported in Hz.
    arguments
        dut struct
        opts.Duration (1,1) double {mustBePositive} = 300
        opts.LimitPpm (1,1) double {mustBePositive} = 50
        opts.RefPpm (1,1) double {mustBePositive} = 2
        opts.Save (1,1) logical = true
        opts.Plot (1,1) logical = true
    end
    dut_write(dut, "CLK:REF:INIT");
    r0 = str2double(split(dut_query(dut, "CLK:REF?"), ","));
    if bitand(r0(1), 4) ~= 0 || bitand(r0(1), 24) ~= 0
        error("clock_accuracy:ref", "DS3231 control register 0x%02X: SQW not at 1 Hz", r0(1));
    end

    dut_write(dut, "CLK:START");
    fprintf("Clock measurement: %d s (DS3231 at %.2f degC)\n", opts.Duration, r0(4)/100);
    t0 = tic;
    while toc(t0) < opts.Duration + 1.5
        pause(min(10, opts.Duration + 1.5 - toc(t0)));
        c = str2double(split(dut_query(dut, "CLK:COUNT?"), ","));
        fprintf("  t = %4.0f s, periods = %d\n", toc(t0), c(1));
        if toc(t0) > 5 && c(1) == 0
            dut_write(dut, "CLK:STOP");
            error("clock_accuracy:nosqw", "No SQW edges on PA15: check DS3231 SQW wiring");
        end
    end
    dut_write(dut, "CLK:STOP");
    c  = str2double(split(dut_query(dut, "CLK:COUNT?"), ","));
    n  = c(1);
    r1 = str2double(split(dut_query(dut, "CLK:REF?"), ","));

    P = zeros(1, n);
    for i = 0:20:n-1
        k = min(20, n - i);
        P(i+1:i+k) = str2double(split(dut_query(dut, sprintf("CLK:DATA? %d,%d", i, k)), ","));
    end

    fnom = dut.tclk;
    y    = P / fnom - 1;
    glitch = abs(y - median(y)) > 100e-6;                 % missed / extra edges
    yv   = y(~glitch);

    res.n_periods   = n;
    res.glitches    = sum(glitch);
    res.overcapture = c(2);
    res.ppm         = mean(yv) * 1e6;
    res.std_ppm     = std(yv) * 1e6;
    res.u_ref_ppm   = opts.RefPpm / sqrt(3);
    res.u_stat_ppm  = res.std_ppm / sqrt(numel(yv));
    res.U_ppm       = 2 * hypot(res.u_ref_ppm, res.u_stat_ppm);
    res.hse_hz      = 8e6 * (1 + res.ppm * 1e-6);
    res.limit_ppm   = opts.LimitPpm;
    res.pass        = res.glitches == 0 && abs(res.ppm) + res.U_ppm <= opts.LimitPpm;
    res.temp_start_c = r0(4) / 100;
    res.temp_end_c   = r1(4) / 100;
    res.ds3231_aging = r0(3);
    res.osf          = bitand(r0(2), 128) ~= 0;

    % Allan deviation (non-overlapping), tau = 1, 2, 4 ... s
    m = 2.^(0:floor(log2(numel(yv) / 4)));
    res.adev_tau = m;
    res.adev = arrayfun(@(mm) sqrt(0.5 * mean(diff(mean(reshape(yv(1:floor(numel(yv)/mm)*mm), mm, []), 1)).^2)), m);

    res.periods     = P;
    res.dut         = rmfield(dut, 's');
    res.test_sw     = repo_info();
    res.timestamp   = string(datetime('now', 'Format', "yyyy-MM-dd'T'HH:mm:ss"));

    fprintf("HSE error: %+.2f ppm  (U = %.2f ppm, k=2; std %.3f ppm, n = %d)  -> %s\n", ...
            res.ppm, res.U_ppm, res.std_ppm, numel(yv), string(ifelse(res.pass, "PASS", "FAIL")));

    if opts.Save
        d = fullfile(fileparts(mfilename('fullpath')), '..', 'data');
        s = rmfield(res, 'periods');
        s.dut = rmfield(s.dut, intersect(fieldnames(s.dut), {'vrefint_raw'}));
        fid = fopen(fullfile(d, 'clock_cal.json'), 'w');
        fwrite(fid, jsonencode(s, 'PrettyPrint', true));
        fclose(fid);
        if ~isfolder(fullfile(d, 'raw')), mkdir(fullfile(d, 'raw')); end
        save(fullfile(d, 'raw', sprintf('P1_clock_%s.mat', ...
             string(datetime('now', 'Format', 'yyyyMMdd_HHmmss')))), 'res');
    end
    if opts.Plot
        figure('Name', 'P1.3 HSE vs DS3231');
        subplot(2,1,1);
        plot(y * 1e6, '.'); hold on; yline(res.ppm, 'r'); grid on;
        xlabel('period #  (1 s each)'); ylabel('HSE error [ppm]');
        title(sprintf('HSE error %+.2f ppm  (U = %.2f ppm, k = 2)', res.ppm, res.U_ppm));
        subplot(2,1,2);
        loglog(res.adev_tau, res.adev, 'o-'); grid on;
        xlabel('\tau [s]'); ylabel('\sigma_y(\tau)'); title('Allan deviation (HSE vs TCXO)');
    end
end

function out = ifelse(c, a, b)
    if c, out = a; else, out = b; end
end
