function [frames, rest, skipped] = frame_decode(buf)
%FRAME_DECODE  Decode binary frames from a byte stream (pure function, no I/O).
%   [frames, rest, skipped] = frame_decode(buf)
%
%   Wire format (little-endian), see firmware Core/Inc/frame.h:
%     A5 5A | type u8 | seq u16 | len u16 | payload[len] | crc16 u16
%     crc16 = CRC-16/CCITT-FALSE over type..payload
%
%   frames  : 1xK struct array with fields type, seq, payload (uint8 row), crcOk
%   rest    : trailing bytes of an incomplete frame (feed back with the next chunk)
%   skipped : bytes discarded while searching for the sync word
    MAX_PAYLOAD = 1024;
    buf = uint8(buf(:).');
    frames = struct('type', {}, 'seq', {}, 'payload', {}, 'crcOk', {});
    skipped = 0;
    L = numel(buf);
    i = 1;
    while true
        while i + 1 <= L && ~(buf(i) == 165 && buf(i+1) == 90)      % sync A5 5A
            i = i + 1;
            skipped = skipped + 1;
        end
        if i + 6 > L
            break;                                                  % header incomplete
        end
        len = double(buf(i+5)) + 256 * double(buf(i+6));
        if len > MAX_PAYLOAD                                        % false sync
            i = i + 1;
            skipped = skipped + 1;
            continue;
        end
        total = 9 + len;
        if i + total - 1 > L
            break;                                                  % frame incomplete
        end
        body  = buf(i+2 : i+6+len);
        crcRx = double(buf(i+7+len)) + 256 * double(buf(i+8+len));
        f.type    = double(buf(i+2));
        f.seq     = double(buf(i+3)) + 256 * double(buf(i+4));
        f.payload = buf(i+7 : i+6+len);
        f.crcOk   = crc16_ccitt(body) == crcRx;
        frames(end+1) = f; %#ok<AGROW>
        i = i + total;
    end
    rest = buf(i:end);
end
