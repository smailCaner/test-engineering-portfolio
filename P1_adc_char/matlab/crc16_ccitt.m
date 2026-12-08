function crc = crc16_ccitt(bytes)
%CRC16_CCITT  CRC-16/CCITT-FALSE (poly 0x1021, init 0xFFFF, no reflection).
%   crc = crc16_ccitt(bytes) returns the CRC as a double in 0..65535.
%   Check value: crc16_ccitt(double('123456789')) == 0x29B1 (10673).
%   Must match firmware Core/Src/crc16.c.
    persistent T
    if isempty(T)
        T = zeros(1, 256);
        for i = 0:255
            c = bitshift(i, 8);
            for k = 1:8
                if bitand(c, 32768)
                    c = bitxor(bitand(bitshift(c, 1), 65535), 4129);
                else
                    c = bitand(bitshift(c, 1), 65535);
                end
            end
            T(i+1) = c;
        end
    end
    crc = 65535;
    b = double(bytes(:)');
    for k = 1:numel(b)
        crc = bitxor(bitand(crc * 256, 65535), T(bitxor(floor(crc / 256), b(k)) + 1));
    end
end
