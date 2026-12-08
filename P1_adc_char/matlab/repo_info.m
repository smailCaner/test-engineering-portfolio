function g = repo_info()
%REPO_INFO  Git commit hash and dirty flag of the test software (traceability).
%   g.commit : full SHA-1, or "unknown" if git is unavailable
%   g.dirty  : true if the working tree has uncommitted changes
%   g.matlab : MATLAB release
    here = fileparts(mfilename('fullpath'));
    g.commit = "unknown";
    g.dirty  = true;
    [st, out] = system(sprintf('git -C "%s" rev-parse HEAD', here));
    if st == 0
        g.commit = string(strtrim(out));
        [st2, d] = system(sprintf('git -C "%s" status --porcelain', here));
        g.dirty = (st2 ~= 0) || ~isempty(strtrim(d));
    end
    g.matlab = string(version('-release'));
end
