function dut_check_errors(dut, context)
%DUT_CHECK_ERRORS  Drain SYST:ERR? and raise an error if the DUT reported any.
    if nargin < 2
        context = "";
    end
    errs = strings(0);
    for k = 1:10                                  % firmware queue depth is 8
        e = dut_query(dut, "SYST:ERR?");
        if startsWith(e, "0,")
            break;
        end
        errs(end+1) = e; %#ok<AGROW>
    end
    if ~isempty(errs)
        error("dut:scpi", "DUT error(s) after '%s': %s", context, strjoin(errs, " | "));
    end
end
