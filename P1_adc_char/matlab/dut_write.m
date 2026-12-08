function dut_write(dut, cmd, check)
%DUT_WRITE  Send a SCPI set command; by default verify the error queue is empty.
    if nargin < 3
        check = true;
    end
    writeline(dut.s, cmd);
    if check
        dut_check_errors(dut, cmd);
    end
end
