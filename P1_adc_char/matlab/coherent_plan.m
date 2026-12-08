function plan = coherent_plan(N, fsTarget, fsigTarget, opts)
%COHERENT_PLAN  Choose TIM3/TIM6 reloads and a DAC table for coherent sampling.
%   plan = coherent_plan(32768, 100e3, 2.5e3)
%
%   ADC  : fs   = Fclk / A3            (A3 = TIM3 ARR + 1)
%   DAC  : fupd = Fclk / A6            (A6 = TIM6 ARR + 1), table of P points
%          holding C sine periods  ->  fsig = fupd * C / P
%   Coherence: the record of N samples holds exactly M signal periods,
%          M = fsig * N / fs = N * C * A3 / (P * A6)   must be an integer,
%   and gcd(M, N) = 1 so every sample hits a different phase of the sine
%   (all codes exercised, no repeating pattern). Both timers share Fclk, so
%   coherence holds exactly regardless of the absolute HSE error.
%
%   Selection: fs within FsTol of target, fsig within FsigTol, DAC update
%   rate <= MaxDacRate, >= MinPointsPerCycle DAC points per period; ranked by
%   fs error, then fsig error, then more points per cycle.
    arguments
        N (1,1) double {mustBeInteger, mustBePositive} = 32768
        fsTarget (1,1) double {mustBePositive} = 100e3
        fsigTarget (1,1) double {mustBePositive} = 2.5e3
        opts.Fclk (1,1) double = 84e6
        opts.FsTol (1,1) double = 0.01
        opts.FsigTol (1,1) double = 0.05
        opts.MinPointsPerCycle (1,1) double = 64
        opts.MaxDacRate (1,1) double = 1e6
        opts.MaxAdcRate (1,1) double = 250e3
        opts.TablePoints double = [512 1024 2048 4096]
    end
    F = opts.Fclk;
    A3list = ceil(F / (fsTarget * (1 + opts.FsTol))) : floor(F / (fsTarget * (1 - opts.FsTol)));
    A6min  = ceil(F / opts.MaxDacRate);
    A6max  = min(65536, floor(F / (opts.MinPointsPerCycle * fsigTarget * (1 - opts.FsigTol))));
    roundtrip = @(a) round(F / round(F / a)) == a;      % Hz command recovers the ARR

    C = [];                                             % candidate rows
    for a3 = A3list
        fs = F / a3;
        if fs > opts.MaxAdcRate || ~roundtrip(a3), continue; end
        for P = opts.TablePoints
            c = 1:floor(P / opts.MinPointsPerCycle);
            for a6 = A6min:A6max
                M = N * c * a3 / (P * a6);
                Mr = round(M);
                fsig = F / a6 * c / P;
                ok = abs(M - Mr) < 1e-9 & abs(fsig / fsigTarget - 1) <= opts.FsigTol;
                if ~any(ok), continue; end
                for k = find(ok)
                    if gcd(Mr(k), N) == 1 && roundtrip(a6)
                        C(end+1, :) = [a3 a6 P c(k) Mr(k) fs fsig(k)]; %#ok<AGROW>
                    end
                end
            end
        end
    end
    if isempty(C)
        error("coherent_plan:none", "No coherent plan found; relax tolerances");
    end
    ppc   = C(:,3) ./ C(:,4);
    score = abs(C(:,6) / fsTarget - 1) * 1e3 + abs(C(:,7) / fsigTarget - 1) - 1e-6 * ppc;
    [~, i] = min(score);
    r = C(i, :);

    plan.N           = N;
    plan.M           = r(5);
    plan.fs          = r(6);
    plan.fsig        = r(7);
    plan.bin_hz      = r(6) / N;
    plan.tim3_arr    = r(1) - 1;
    plan.tim6_arr    = r(2) - 1;
    plan.dac_rate    = F / r(2);
    plan.npts        = r(3);
    plan.cycles      = r(4);
    plan.points_per_cycle = r(3) / r(4);
    plan.fs_cmd_hz   = round(F / r(1));
    plan.dac_cmd_hz  = round(F / r(2));
    plan.fclk        = F;
    plan.candidates  = size(C, 1);
end
