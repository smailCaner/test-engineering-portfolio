function res = clock_ntp_crosscheck(dut, opts)
%CLOCK_NTP_CROSSCHECK  Third-reference check: HSE and DS3231 against UTC via NTP.
%   res = clock_ntp_crosscheck(dut, Duration=1800)
%
%   Why: clock_accuracy() measures HSE relative to the DS3231 only. A +72 ppm
%   result cannot tell which of the two oscillators is off. Here both are
%   compared with UTC in the same time window:
%     - every PollPeriod s the free-running 32-bit TIM2 counter (84 MHz, from HSE)
%       is read with CLK:DIAG? and time-stamped with the PC clock;
%     - every NtpEvery polls the PC clock offset to UTC is measured with SNTP
%       (min-delay of 4 queries to one fixed server IP);
%     - a line fit of unwrapped ticks vs UTC gives the HSE frequency;
%     - the DS3231 SQW periods are captured at the same time (CLK:START), so
%       y(DS3231 vs UTC) = y(HSE vs UTC) - y(HSE vs DS3231).
%   Resolution: ~ (2 x NTP jitter) / Duration, i.e. ~1-3 ppm for 1800 s on a
%   typical internet path. Asymmetric network delay is the main systematic error.
    arguments
        dut struct
        opts.Duration (1,1) double {mustBePositive} = 1800
        opts.PollPeriod (1,1) double {mustBePositive} = 5
        opts.NtpEvery (1,1) double {mustBeInteger, mustBePositive} = 6
        opts.NtpServer (1,1) string = "time.google.com"
        opts.Plot (1,1) logical = true
    end
    ip = string(java.net.InetAddress.getByName(char(opts.NtpServer)).getHostAddress());
    u  = udpport("byte", "Timeout", 1);
    cleanup = onCleanup(@() delete(u));
    [o0, d0] = sntp_best(u, ip, 4);
    if isnan(o0)
        error("ntp:unreachable", "No SNTP reply from %s (%s). UDP port 123 blocked?", opts.NtpServer, ip);
    end
    fprintf("NTP %s (%s): PC offset %+.1f ms, delay %.1f ms\n", opts.NtpServer, ip, 1e3*o0, 1e3*d0);

    dut_write(dut, "CLK:REF:INIT");
    dut_write(dut, "CLK:START");
    npoll = floor(opts.Duration / opts.PollPeriod) + 1;
    tq = nan(npoll, 1);  cnt = nan(npoll, 1);
    tn = [];  on = [];  dn = [];
    t0 = tic;
    for k = 1:npoll
        while toc(t0) < (k - 1) * opts.PollPeriod, pause(0.01); end
        a = now_unix();
        rep = dut_query(dut, "CLK:DIAG?");
        b = now_unix();
        tq(k)  = (a + b) / 2;
        cnt(k) = sscanf(char(extractAfter(rep, "cnt=")), "%f", 1);
        if mod(k - 1, opts.NtpEvery) == 0
            [o, d] = sntp_best(u, ip, 4);
            if ~isnan(o)
                tn(end+1) = now_unix(); on(end+1) = o; dn(end+1) = d; %#ok<AGROW>
            end
        end
        if mod(k, 60) == 0
            fprintf("  t = %5.0f s / %d s\n", toc(t0), opts.Duration);
        end
    end
    dut_write(dut, "CLK:STOP");

    % ---- HSE vs UTC ------------------------------------------------------------
    d = diff(cnt);  d(d < 0) = d(d < 0) + 2^32;              % one wrap per <= 51 s
    ticks = [0; cumsum(d)];
    utc   = tq + interp1(tn, on, tq, 'linear', 'extrap');    % PC time -> UTC
    p     = polyfit(utc - utc(1), ticks, 1);
    resid = ticks - polyval(p, utc - utc(1));
    f_hat = p(1);
    fnom  = dut.tclk;
    res.hse_vs_utc_ppm = (f_hat / fnom - 1) * 1e6;
    % fit standard error + NTP end-point uncertainty (half the median delay at each end)
    T   = utc(end) - utc(1);
    se  = std(resid / fnom) / sqrt(numel(resid)) / T * sqrt(12) * 1e6;
    u_ntp = sqrt(2) * (median(dn) / 2) / T * 1e6 / sqrt(3);
    res.U_hse_ppm = 2 * hypot(se, u_ntp);

    % ---- DS3231 vs HSE in the same window -------------------------------------
    c = str2double(split(dut_query(dut, "CLK:COUNT?"), ","));
    n = c(1);  P = zeros(1, n);
    for i = 0:20:n-1
        m = min(20, n - i);
        P(i+1:i+m) = str2double(split(dut_query(dut, sprintf("CLK:DATA? %d,%d", i, m)), ","));
    end
    res.hse_vs_ds3231_ppm = (mean(P) / fnom - 1) * 1e6;
    res.ds3231_vs_utc_ppm = res.hse_vs_utc_ppm - res.hse_vs_ds3231_ppm;
    res.pc_vs_utc_ppm     = -polyfit(tn - tn(1), on, 1) * [1; 0] * 1e6;  % drift of PC clock

    res.duration_s  = T;
    res.ntp_server  = opts.NtpServer;  res.ntp_ip = ip;
    res.ntp_delay_ms_median = 1e3 * median(dn);
    res.n_polls = npoll;  res.n_ntp = numel(on);  res.n_sqw = n;
    res.dut = rmfield(dut, 's');  res.test_sw = repo_info();
    res.timestamp = string(datetime('now', 'Format', "yyyy-MM-dd'T'HH:mm:ss"));

    fprintf("\nHSE    vs UTC    : %+7.2f ppm  (U = %.2f ppm, k=2)\n", res.hse_vs_utc_ppm, res.U_hse_ppm);
    fprintf("HSE    vs DS3231 : %+7.2f ppm  (same window)\n", res.hse_vs_ds3231_ppm);
    fprintf("DS3231 vs UTC    : %+7.2f ppm  (spec +-2 ppm, 0..40 degC)\n", res.ds3231_vs_utc_ppm);
    fprintf("PC clock vs UTC  : %+7.2f ppm  (info)\n", res.pc_vs_utc_ppm);

    d = fullfile(fileparts(mfilename('fullpath')), '..', 'data');
    fid = fopen(fullfile(d, 'clock_ntp_crosscheck.json'), 'w');
    fwrite(fid, jsonencode(res, 'PrettyPrint', true));  fclose(fid);

    if opts.Plot
        figure('Name', 'P1.3 NTP cross-check');
        subplot(2,1,1); plot(tn - tn(1), 1e3 * on, 'o-'); grid on;
        xlabel('t [s]'); ylabel('PC - UTC [ms]'); title('PC clock offset (SNTP)');
        subplot(2,1,2); plot(utc - utc(1), 1e6 * resid / fnom, '.'); grid on;
        xlabel('t [s]'); ylabel('residual [\mus]');
        title(sprintf('HSE vs UTC fit residuals: %+.2f ppm', res.hse_vs_utc_ppm));
    end
end

% ---------------------------------------------------------------------------
function t = now_unix()
    t = posixtime(datetime('now', 'TimeZone', 'UTC'));
end

function [off, del] = sntp_best(u, ip, nq)
% Minimum-delay sample of nq SNTP queries (RFC 4330).
    off = NaN;  del = Inf;
    for q = 1:nq
        flush(u);
        pkt = zeros(1, 48, 'uint8');  pkt(1) = 0x23;            % LI 0, VN 4, mode 3
        t1 = now_unix();
        write(u, pkt, "uint8", ip, 123);
        r = read(u, 48, "uint8");
        t4 = now_unix();
        if numel(r) < 48, continue; end
        T2 = ntp_time(r(33:40));  T3 = ntp_time(r(41:48));
        d = (t4 - t1) - (T3 - T2);
        if d < del
            del = d;  off = ((T2 - t1) + (T3 - t4)) / 2;
        end
        pause(0.05);
    end
    if isinf(del), del = NaN; end
end

function t = ntp_time(b)
    b = double(b);
    s = b(1)*2^24 + b(2)*2^16 + b(3)*2^8 + b(4);
    f = (b(5)*2^24 + b(6)*2^16 + b(7)*2^8 + b(8)) / 2^32;
    t = s + f - 2208988800;                                      % NTP epoch 1900 -> Unix 1970
end
