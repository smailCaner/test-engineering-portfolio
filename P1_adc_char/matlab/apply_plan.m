function apply_plan(dut, plan, amp, offset)
%APPLY_PLAN  Program a coherent_plan() into the DUT and verify the timer reloads.
%   apply_plan(dut, plan, 1800, 2048)
    arguments
        dut struct
        plan struct
        amp (1,1) double {mustBeInteger, mustBeNonnegative} = 1800
        offset (1,1) double {mustBeInteger, mustBeNonnegative} = 2048
    end
    dut_write(dut, sprintf("CONF:SRAT %d", plan.fs_cmd_hz));
    dut_write(dut, sprintf("CONF:DAC:SINE %d,%d,%d,%d,%d", plan.dac_cmd_hz, plan.npts, ...
                           plan.cycles, amp, offset));
    arr3 = str2double(dut_query(dut, "CONF:SRAT:ARR?"));
    d    = split(dut_query(dut, "CONF:DAC?"), ",");
    arr6 = str2double(d(3));
    if arr3 ~= plan.tim3_arr || arr6 ~= plan.tim6_arr
        error("apply_plan:arr", "Timer reload mismatch: TIM3 %d (want %d), TIM6 %d (want %d)", ...
              arr3, plan.tim3_arr, arr6, plan.tim6_arr);
    end
    pause(0.05);                                   % let the DAC output settle
end
