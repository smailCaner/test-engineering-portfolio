function acq = adc_acquire(dut, n, opts)
%ADC_ACQUIRE  Acquire an ADC record from the P1 DUT with full traceability.
%   acq = adc_acquire(dut, n)
%   acq = adc_acquire(dut, n, SampleRate=100e3, Save=true, Tag="sine_3k5")
%
%   Inputs
%     dut   struct from dut_open()
%     n     number of samples, 1..32768
%   Options
%     SampleRate   set ADC rate first (S/s); [] keeps the current setting
%     Calibration  [] = load ../data/adc_cal.json if present, else identity;
%                  or a struct (gain, offset) or a path to a JSON file
%     Retries      re-acquire on CRC / sequence / status errors (default 2)
%     Save         write ../data/raw/P1_<Tag>_<timestamp>.mat
%     Tag          short label used in the file name
%
%   Output struct acq
%     codes        uint16 raw ADC codes (row)
%     codes_cal    double, calibrated codes: (codes - offset) / gain
%     volts        double, codes_cal * VDDA / 4096
%     fs           actual sample rate (S/s), from TIM3 ARR
%     stimulus     DAC configuration at acquisition time
%     dut          identity: idn, uid, fw, vdda, vrefint_cal ...
%     cal          calibration used (gain, offset, source)
%     integrity    frames, crcErr, seqErr, resyncBytes, status, attempts, ok
%     test_sw      git commit, dirty flag, MATLAB release
%     timestamp    ISO 8601 local time
    arguments
        dut struct
        n (1,1) double {mustBeInteger, mustBeInRange(n, 1, 32768)}
        opts.SampleRate double = []
        opts.Calibration = []
        opts.Retries (1,1) double {mustBeInteger, mustBeNonnegative} = 2
        opts.Save (1,1) logical = false
        opts.Tag (1,1) string = "acq"
        opts.Timeout (1,1) double {mustBePositive} = 3
    end

    % ---- configuration snapshot -------------------------------------------
    if ~isempty(opts.SampleRate)
        dut_write(dut, sprintf("CONF:SRAT %d", round(opts.SampleRate)));
    end
    fs  = str2double(dut_query(dut, "CONF:SRAT?"));
    arr = str2double(dut_query(dut, "CONF:SRAT:ARR?"));
    d   = split(dut_query(dut, "CONF:DAC?"), ",");
    stim = struct('mode', d(1), 'update_rate', str2double(d(2)), 'tim6_arr', str2double(d(3)), ...
                  'npts', str2double(d(4)), 'cycles', str2double(d(5)), ...
                  'amp', str2double(d(6)), 'offset', str2double(d(7)), 'f_sig', NaN);
    if stim.mode == "SINE"
        stim.f_sig = stim.update_rate * stim.cycles / stim.npts;
    end
    dut_check_errors(dut, "configuration");

    % ---- acquisition with retry -------------------------------------------
    tout = opts.Timeout + n / fs;
    for attempt = 1:opts.Retries + 1
        [codes, integ] = read_block(dut.s, n, tout);
        integ.attempts = attempt;
        if integ.ok
            break;
        end
        warning("adc_acquire:retry", ...
            "Attempt %d failed (status=%g, crc=%d, seq=%d, missing frames=[%s], bytes=%d/%d)", ...
            attempt, integ.status, integ.crcErr, integ.seqErr, num2str(integ.missingSeq), ...
            integ.bytes, integ.bytesExpected);
        pause(0.1);
        flush(dut.s);
        writeline(dut.s, "*CLS");
    end
    if ~integ.ok
        error("adc_acquire:failed", "Acquisition failed after %d attempts", integ.attempts);
    end
    if integ.arr ~= arr
        error("adc_acquire:arr", "TIM3 ARR changed during acquisition (%d -> %d)", arr, integ.arr);
    end

    % ---- calibration --------------------------------------------------------
    cal = resolve_cal(opts.Calibration);
    codes_cal = (double(codes) - cal.offset) ./ cal.gain;

    % ---- assemble -----------------------------------------------------------
    acq.codes     = codes;
    acq.codes_cal = codes_cal;
    acq.volts     = codes_cal * dut.vdda / 4096;
    acq.n         = n;
    acq.fs        = fs;
    acq.tim3_arr  = arr;
    acq.stimulus  = stim;
    acq.dut       = rmfield(dut, 's');
    acq.cal       = cal;
    acq.integrity = integ;
    acq.test_sw   = repo_info();
    acq.timestamp = string(datetime('now', 'Format', "yyyy-MM-dd'T'HH:mm:ss"));
    acq.file      = "";

    if opts.Save
        rawDir = fullfile(fileparts(mfilename('fullpath')), '..', 'data', 'raw');
        if ~isfolder(rawDir), mkdir(rawDir); end
        fname = sprintf("P1_%s_%s.mat", opts.Tag, string(datetime('now', 'Format', 'yyyyMMdd_HHmmss')));
        acq.file = string(fullfile(rawDir, fname));
        save(acq.file, 'acq', '-v7');
    end
end

% ===========================================================================
function [codes, I] = read_block(s, n, tout)
% Phase 1: drain the port into a preallocated buffer as fast as possible.
% Phase 2: decode and verify offline. Decoding inside the read loop (as in
% v1) slowed the host reader on the first, JIT-cold call and one whole
% 1024-byte frame was lost (seq gap, no CRC error) -> keep the reader minimal.
    nData = ceil(2 * n / 1024);
    total = 2 * n + 9 * nData + 25;                     % data frames + ACQ_END
    raw   = zeros(1, total + 4096, 'uint8');
    got_b = 0;
    I = struct('frames', 0, 'crcErr', 0, 'seqErr', 0, 'missingSeq', [], 'resyncBytes', 0, ...
               'bytes', 0, 'bytesExpected', total, 'status', NaN, 'nReported', NaN, 'arr', NaN, ...
               'framesReported', NaN, 'attempts', 0, 'ok', false, 'transfer_s', NaN);

    flush(s, "input");
    writeline(s, sprintf("MEAS:ACQ? %d", n));
    t0 = tic;
    while got_b < total
        nb = s.NumBytesAvailable;
        if nb > 0
            nb = min(nb, numel(raw) - got_b);
            raw(got_b+1:got_b+nb) = uint8(read(s, nb, "uint8"));
            got_b = got_b + nb;
            % error path: firmware sends ACQ_END only (25 bytes, type 2 first)
            if got_b >= 25 && raw(1) == 165 && raw(2) == 90 && raw(3) == 2
                break;
            end
        elseif toc(t0) > tout
            I.status = -1;                                  % host timeout
            break;
        else
            pause(0.0005);
        end
    end
    I.transfer_s = toc(t0);
    I.bytes = got_b;

    [F, ~, I.resyncBytes] = frame_decode(raw(1:got_b));
    codes  = zeros(1, n, 'uint16');
    got    = 0;
    seen   = false(1, nData);
    for k = 1:numel(F)
        f = F(k);
        if ~f.crcOk
            I.crcErr = I.crcErr + 1;
            continue;
        end
        if f.type == 1                                      % FRAME_ADC_DATA
            if f.seq >= nData || seen(f.seq + 1)
                I.seqErr = I.seqErr + 1;
                continue;
            end
            seen(f.seq + 1) = true;
            v  = typecast(f.payload, 'uint16');
            i0 = f.seq * 512;                               % place by sequence number
            m  = min(numel(v), n - i0);
            codes(i0+1:i0+m) = v(1:m);
            got = got + m;
            I.frames = I.frames + 1;
        elseif f.type == 2                                  % FRAME_ACQ_END
            p = double(typecast(f.payload, 'uint32'));
            I.nReported      = p(1);
            I.arr            = p(2);
            I.status         = p(3);
            I.framesReported = p(4);
        end
    end
    I.missingSeq = find(~seen) - 1;
    I.seqErr = I.seqErr + numel(I.missingSeq) * (I.status == 0);
    if got < n
        codes = codes(1:got);                               % never return holes as zeros
    end
    I.ok = I.status == 0 && I.crcErr == 0 && I.seqErr == 0 && got == n && ...
           I.nReported == n && I.framesReported == nData;
end

function cal = resolve_cal(c)
    here = fileparts(mfilename('fullpath'));
    defaultFile = fullfile(here, '..', 'data', 'adc_cal.json');
    if isempty(c)
        if isfile(defaultFile)
            c = defaultFile;
        else
            cal = struct('gain', 1, 'offset', 0, 'source', "none (uncalibrated)");
            return;
        end
    end
    if ischar(c) || isstring(c)
        j = jsondecode(fileread(c));
        cal = struct('gain', j.gain, 'offset', j.offset, 'source', string(c));
    elseif isstruct(c)
        cal = struct('gain', c.gain, 'offset', c.offset, 'source', "struct argument");
    else
        error("adc_acquire:cal", "Calibration must be [], a struct or a JSON path");
    end
    if ~(isscalar(cal.gain) && cal.gain > 0.9 && cal.gain < 1.1)
        error("adc_acquire:cal", "Implausible calibration gain %g", cal.gain);
    end
end
