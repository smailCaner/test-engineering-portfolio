function reply = dut_query(dut, cmd)
%DUT_QUERY  Send a SCPI query and return the trimmed text reply.
    writeline(dut.s, cmd);
    reply = readline(dut.s);
    if isempty(reply) || ismissing(reply)
        error("dut_query:timeout", "No reply to '%s' on %s", cmd, dut.port);
    end
    reply = strtrim(reply);
end
