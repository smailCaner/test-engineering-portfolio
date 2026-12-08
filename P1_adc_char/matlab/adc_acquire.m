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
            "Attempt %d failed (status=%g, crc=%d, seq=%d, got=%d/%d)", attempt, ...
            integ.status, integ.crcErr, integ.seqErr, numel(codes), n);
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
    flush(s, "input");
    writeline(s, sprintf("MEAS:ACQ? %d", n));
    codes  = zeros(1, n, 'uint16');
    got    = 0;
    expSeq = 0;
    buf    = uint8([]);
    I = struct('frames', 0, 'crcErr', 0, 'seqErr', 0, 'resyncBytes', 0, 'bytes', 0, ...
               'status', NaN, 'nReported', NaN, 'arr', NaN, 'framesReported', NaN, ...
               'attempts', 0, 'ok', false, 'transfer_s', NaN);
    t0 = tic;
    done = false;
    while ~done
        nb = s.NumBytesAvailable;
        if nb == 0
            if toc(t0) > tout
                I.status = -1;                                  % host timeout
                break;
            end
            pause(0.001);
            continue;
        end
        chunk = uint8(read(s, nb, "uint8"));
        I.bytes = I.bytes + nb;
        [F, buf, skipped] = frame_decode([buf chunk]);
        I.resyncBytes = I.resyncBytes + skipped;
        for k = 1:numel(F)
            f = F(k);
            if ~f.crcOk
                I.crcErr = I.crcErr + 1;
                continue;
            end
            if f.type == 1                                      % FRAME_ADC_DATA
                if f.seq ~= expSeq
                    I.seqErr = I.seqErr + 1;
                end
                expSeq = mod(f.seq + 1, 65536);
                v = typecast(f.payload, 'uint16');
                m = min(numel(v), n - got);
                codes(got+1:got+m) = v(1:m);
                got = got + m;
                I.frames = I.frames + 1;
            elseif f.type == 2                                  % FRAME_ACQ_END
                p = double(typecast(f.payload, 'uint32'));
                I.nReported      = p(1);
                I.arr            = p(2);
                I.status         = p(3);
                I.framesReported = p(4);
                done = true;
                break;
            end
        end
    end
    I.transfer_s = toc(t0);
    codes = codes(1:got);
    I.ok = I.status == 0 && I.crcErr == 0 && I.seqErr == 0 && got == n && ...
           I.nReported == n && I.framesReported == I.frames;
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
