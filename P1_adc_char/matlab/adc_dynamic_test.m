function r = adc_dynamic_test(codes, fs, opts)
%ADC_DYNAMIC_TEST  Single-tone FFT test: SNR, SINAD, THD, SFDR, ENOB (IEEE 1241 style).
%   r = adc_dynamic_test(acq.codes, acq.fs, M=819)
%
%   Window "rect" (default) requires coherent sampling (M integer, gcd(M,N)=1):
%   all signal energy is in bin M, no window correction needed (IEEE 1241 §4.1.4).
%   Window "bh" (4-term Blackman-Harris, +-5 bins per tone) for non-coherent records.
%
%   Spectrum scaling: P(k) = 2|X(k)|^2 / (N * sum(w.^2)), so the sum of P over any
%   band is the true signal power in that band (codes^2) for any window.
%
%   Definitions (powers summed over bins 1..N/2, DC bins excluded):
%     Psig  fundamental bins            Ph   harmonics 2..H, aliased into 0..fs/2
%     Pnd   everything except DC+fund   Pn   Pnd - Ph
%     SINAD = 10 log10(Psig/Pnd)        SNR  = 10 log10(Psig/Pn)
%     THD   = 10 log10(Ph/Psig) [dBc]   SFDR = Psig peak / largest other bin [dBc]
%     ENOB    = (SINAD - 1.76) / 6.02             (at the applied amplitude)
%     ENOB_FS = (SINAD - 1.76 - A_dBFS) / 6.02    (referred to a full-scale sine,
%               equivalent to IEEE 1241 ENOB = log2(FSR / (sqrt(12) * NAD_rms)))
    arguments
        codes {mustBeNumeric, mustBeVector}
        fs (1,1) double {mustBePositive}
        opts.M double = []
        opts.NumHarmonics (1,1) double {mustBeInteger, mustBePositive} = 10
        opts.Window (1,1) string {mustBeMember(opts.Window, ["rect", "bh"])} = "rect"
        opts.FullScaleCodes (1,1) double {mustBePositive} = 4096
        opts.Plot (1,1) logical = false
        opts.Title (1,1) string = ""
    end
    x = double(codes(:));
    N = numel(x);
    if mod(N, 2), error("adc_dynamic_test:N", "N must be even"); end
    if opts.Window == "rect"
        w = ones(N, 1);  span = 0;
    else
        w = blackmanharris(N, 'periodic');  span = 5;
    end

    X = fft((x - mean(x)) .* w);
    P = 2 * abs(X(1:N/2+1)).^2 / (N * sum(w.^2));
    P([1 end]) = P([1 end]) / 2;                     % DC and Nyquist are not doubled
    kidx = (0:N/2)';                                 % 0-based bin numbers

    % ---- fundamental --------------------------------------------------------
    if isempty(opts.M)
        [~, i] = max(P(span+2:end));  M = i + span;
    else
        M = opts.M;
    end
    isDC   = kidx <= span;
    isFund = abs(kidx - M) <= span;

    % ---- harmonics (with aliasing) -----------------------------------------
    H = opts.NumHarmonics;
    hb = zeros(H-1, 1);
    isHarm = false(size(kidx));
    for h = 2:H
        b = mod(h * M, N);
        if b > N/2, b = N - b; end
        hb(h-1) = b;
        isHarm = isHarm | abs(kidx - b) <= span;
    end
    isHarm = isHarm & ~isFund & ~isDC;

    Psig = sum(P(isFund));
    Pnd  = sum(P(~isFund & ~isDC));
    Ph   = sum(P(isHarm));
    Pn   = Pnd - Ph;
    Pspur = max(P(~isFund & ~isDC));
    [~, ispur] = max(P .* (~isFund & ~isDC));

    FS   = opts.FullScaleCodes;
    A    = sqrt(2 * Psig);                           % sine amplitude [codes]
    r.N            = N;
    r.fs           = fs;
    r.M            = M;
    r.fin          = M * fs / N;
    r.window       = opts.Window;
    r.amp_codes    = A;
    r.amp_dbfs     = 20 * log10(A / (FS/2));
    r.snr_db       = 10 * log10(Psig / Pn);
    r.sinad_db     = 10 * log10(Psig / Pnd);
    r.thd_dbc      = 10 * log10(Ph / Psig);
    r.sfdr_dbc     = 10 * log10(max(P(isFund)) / Pspur);
    r.sfdr_dbfs    = r.sfdr_dbc - r.amp_dbfs;
    r.sfdr_freq    = kidx(ispur) * fs / N;
    r.enob         = (r.sinad_db - 1.76) / 6.02;
    r.enob_fs      = (r.sinad_db - 1.76 - r.amp_dbfs) / 6.02;
    r.noise_rms_codes = sqrt(Pn);
    nb = sum(~isFund & ~isDC & ~isHarm);
    r.noise_floor_dbfs_bin = 10 * log10(Pn / nb / (FS^2 / 8));
    r.nsd_dbfs_hz  = 10 * log10(Pn / (fs/2) / (FS^2 / 8));

    hp = arrayfun(@(b) sum(P(abs(kidx - b) <= span)), hb);
    r.harmonics = table((2:H)', hb * fs / N, hb, 10*log10(hp / Psig), ...
        'VariableNames', {'h', 'freq_hz', 'bin', 'dBc'});

    % ---- largest spurs (local maxima outside DC/fund) ------------------------
    Pm = P;  Pm(isFund | isDC) = 0;
    [pk, loc] = findpeaks(Pm, 'SortStr', 'descend', 'NPeaks', 6);
    lab = strings(numel(loc), 1);
    for i = 1:numel(loc)
        h = find(abs(hb - kidx(loc(i))) <= span, 1);
        if isempty(h), lab(i) = "non-harmonic"; else, lab(i) = "H" + (h + 1); end
    end
    r.spurs = table(kidx(loc) * fs / N, kidx(loc), 10*log10(pk / max(P(isFund))), lab, ...
        'VariableNames', {'freq_hz', 'bin', 'dBc', 'source'});

    r.f       = kidx * fs / N;
    r.P_dbfs  = 10 * log10(P / (FS^2 / 8) + 1e-30);

    if opts.Plot
        plot_spectrum(r, opts.Title);
    end
end

function plot_spectrum(r, ttl)
    figure('Name', "P1.4 dynamic test " + ttl);
    plot(r.f / 1e3, r.P_dbfs, 'Color', [0.1 0.45 0.8]); hold on; grid on;
    hk = r.harmonics;
    plot(hk.freq_hz / 1e3, r.P_dbfs(hk.bin + 1), 'v', 'Color', [0.85 0.35 0.1], ...
         'MarkerFaceColor', [0.85 0.35 0.1]);
    text(hk.freq_hz / 1e3, r.P_dbfs(hk.bin + 1) + 4, "H" + string(hk.h), ...
         'HorizontalAlignment', 'center', 'FontSize', 8, 'Color', [0.85 0.35 0.1]);
    ylim([-150 5]); xlim([0 r.fs / 2e3]);
    xlabel('f [kHz]'); ylabel('dBFS');
    title(sprintf('%s  f_{in} = %.1f Hz, N = %d, %s window', ttl, r.fin, r.N, r.window));
    s = sprintf(['A = %.2f dBFS\nSNR = %.2f dB\nSINAD = %.2f dB\nTHD = %.2f dBc\n' ...
                 'SFDR = %.2f dBc\nENOB = %.2f bit\nENOB_{FS} = %.2f bit'], ...
                r.amp_dbfs, r.snr_db, r.sinad_db, r.thd_dbc, r.sfdr_dbc, r.enob, r.enob_fs);
    text(0.98, 0.97, s, 'Units', 'normalized', 'HorizontalAlignment', 'right', ...
         'VerticalAlignment', 'top', 'FontName', 'Consolas', 'BackgroundColor', 'w', ...
         'EdgeColor', [0.6 0.6 0.6]);
end
