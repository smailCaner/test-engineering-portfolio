function dut = dut_open(port, opts)
%DUT_OPEN  Connect to the P1 ADC DUT firmware and read its identity.
%   dut = dut_open("COM5")
%   Returns a struct: s (serialport), port, idn, vendor, model, uid, fw,
%   tclk (timer clock Hz), vdda (V, from VREFINT), vrefint_cal, vrefint_raw.
%   Errors if *IDN? does not identify the expected firmware or the DUT
%   reports SCPI errors during the handshake.
    arguments
        port (1,1) string = "COM5"
        opts.Timeout (1,1) double {mustBePositive} = 5
        opts.ExpectedModel (1,1) string = "P1-ADC-DUT"
    end
    s = serialport(port, 115200, "Timeout", opts.Timeout);   % baud ignored by USB CDC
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
