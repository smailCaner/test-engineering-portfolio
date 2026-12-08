function dut = dut_open(port, opts)
%DUT_OPEN  Connect to the P1 ADC DUT firmware and read its identity.
%   dut = dut_open("COM5")
%   dut = dut_open("auto")   % probe every free COM port with *IDN?
%   Returns a struct: s (serialport), port, idn, vendor, model, uid, fw,
%   tclk (timer clock Hz), vdda (V, from VREFINT), vrefint_cal, vrefint_raw.
%   Errors if *IDN? does not identify the expected firmware or the DUT
%   reports SCPI errors during the handshake.
    arguments
        port (1,1) string = "auto"
        opts.Timeout (1,1) double {mustBePositive} = 5
        opts.ExpectedModel (1,1) string = "P1-ADC-DUT"
    end
    stale = serialportfind;                 % objects left over by a script that errored
    if ~isempty(stale)
        fprintf("Releasing %d stale serialport object(s): %s\n", numel(stale), strjoin([stale.Port], ", "));
        delete(stale);
    end
    if port == "auto"
        port = find_dut_port(opts.ExpectedModel);
    end
    try
        s = serialport(port, 115200, "Timeout", opts.Timeout);   % baud ignored by USB CDC
    catch ME
        error("dut_open:port", ['Cannot open %s (%s).\n' ...
              'Free ports: %s | All ports: %s\n' ...
              'If listed under All but not Free: another program or a leftover MATLAB object ' ...
              'holds it -> run  delete(serialportfind); clear all'], port, ME.message, ...
              strjoin(serialportlist("available"), ", "), strjoin(serialportlist("all"), ", "));
    end
    configureTerminator(s, "LF");
    flush(s);

    dut.s    = s;
    dut.port = port;
    dut_write(dut, "*CLS", false);

    dut.idn = dut_query(dut, "*IDN?");
    p = split(dut.idn, ",");
    if numel(p) ~= 4 || p(2) ~= opts.ExpectedModel
        error("dut_open:idn", "Unexpected *IDN? reply on %s: '%s'", port, dut.idn);
    end
    dut.vendor = p(1);
    dut.model  = p(2);
    dut.uid    = p(3);
    dut.fw     = p(4);
    dut.tclk   = str2double(dut_query(dut, "SYST:TCLK?"));

    v = str2double(split(dut_query(dut, "MEAS:VREF?"), ","));
    dut.vdda        = v(1);
    dut.vrefint_cal = v(2);
    dut.vrefint_raw = v(3);
    dut_check_errors(dut);
end

function port = find_dut_port(model)
% Probe every free serial port with *IDN? and return the one running our firmware.
    ports = serialportlist("available");
    for p = ports
        try
            t = serialport(p, 115200, "Timeout", 1);
            configureTerminator(t, "LF");
            flush(t);
            writeline(t, "*IDN?");
            r = readline(t);
            clear t
            if ~isempty(r) && contains(r, model)
                port = p;
                fprintf("DUT found on %s\n", p);
                return;
            end
        catch
        end
    end
    error("dut_open:notfound", ['No port answered *IDN? with %s. Free ports: [%s], all ports: [%s].\n' ...
          'Check that the CN5 micro-USB cable is connected and the firmware is running (green LED blinking).'], ...
          model, strjoin(ports, ", "), strjoin(serialportlist("all"), ", "));
end
