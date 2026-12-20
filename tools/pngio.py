"""Minimal stdlib PNG reader/writer for the offline asset pipeline.

Only 8-bit RGBA, non-interlaced PNG is accepted as a frame format (see docs/06).
Other colour types are reported as format errors instead of being converted.
"""
import struct
import zlib

SIGNATURE = b'\x89PNG\r\n\x1a\n'
COLOR_TYPES = {0: 'grayscale', 2: 'RGB', 3: 'indexed', 4: 'grayscale+alpha', 6: 'RGBA'}


class PngError(ValueError):
    """Raised with a short machine code and a human message."""

    def __init__(self, code, message):
        super().__init__(message)
        self.code = code


def _chunks(data):
    if data[:8] != SIGNATURE:
        raise PngError('png_signature', 'not a PNG file (bad signature)')
    pos = 8
    while pos + 12 <= len(data):
        length, = struct.unpack('>I', data[pos:pos + 4])
        kind = data[pos + 4:pos + 8]
        if pos + 12 + length > len(data):
            raise PngError('png_corrupt', 'truncated chunk ' + kind.decode('latin-1'))
        body = data[pos + 8:pos + 8 + length]
        crc, = struct.unpack('>I', data[pos + 8 + length:pos + 12 + length])
        if zlib.crc32(kind + body) != crc:
            raise PngError('png_corrupt', 'CRC mismatch in chunk ' + kind.decode('latin-1'))
        yield kind, body
        if kind == b'IEND':
            return
        pos += 12 + length
    raise PngError('png_corrupt', 'missing IEND chunk')


def _paeth(a, b, c):
    p = a + b - c
    pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
    if pa <= pb and pa <= pc:
        return a
    return b if pb <= pc else c


def read_rgba(path):
    """Return (width, height, bytearray RGBA pixels)."""
    with open(path, 'rb') as f:
        data = f.read()
    header = None
    idat = []
    for kind, body in _chunks(data):
        if kind == b'IHDR':
            header = struct.unpack('>IIBBBBB', body)
        elif kind == b'IDAT':
            idat.append(body)
    if header is None:
        raise PngError('png_corrupt', 'missing IHDR chunk')
    w, h, depth, ctype, _comp, _filt, interlace = header
    if ctype != 6 or depth != 8:
        name = COLOR_TYPES.get(ctype, 'unknown')
        raise PngError('png_not_rgba', f'expected 8-bit RGBA, got {depth}-bit {name}')
    if interlace:
        raise PngError('png_interlaced', 'interlaced PNG is not supported')
    try:
        raw = zlib.decompress(b''.join(idat))
    except zlib.error as e:
        raise PngError('png_corrupt', 'IDAT decompress failed: ' + str(e)) from None
    stride = w * 4
    if len(raw) != h * (stride + 1):
        raise PngError('png_corrupt', 'pixel data length does not match IHDR size')
    out = bytearray(h * stride)
    prev = bytearray(stride)
    for y in range(h):
        base = y * (stride + 1)
        ftype = raw[base]
        line = bytearray(raw[base + 1:base + 1 + stride])
        if ftype == 1:
            for i in range(4, stride):
                line[i] = (line[i] + line[i - 4]) & 255
        elif ftype == 2:
            for i in range(stride):
                line[i] = (line[i] + prev[i]) & 255
        elif ftype == 3:
            for i in range(stride):
                left = line[i - 4] if i >= 4 else 0
                line[i] = (line[i] + ((left + prev[i]) >> 1)) & 255
        elif ftype == 4:
            for i in range(stride):
                left = line[i - 4] if i >= 4 else 0
                up_left = prev[i - 4] if i >= 4 else 0
                line[i] = (line[i] + _paeth(left, prev[i], up_left)) & 255
        elif ftype != 0:
            raise PngError('png_corrupt', f'unknown filter type {ftype} on row {y}')
        out[y * stride:(y + 1) * stride] = line
        prev = line
    return w, h, out


CHANNELS = {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}


def decode_any(data):
    """Decode an 8-bit grayscale / RGB / indexed / gray+alpha / RGBA PNG (bytes) to (w, h, RGBA).
    Used only to import provider output; frames on disk stay strict RGBA (read_rgba)."""
    header, idat, plte, trns = None, [], b'', b''
    for kind, body in _chunks(data):
        if kind == b'IHDR':
            header = struct.unpack('>IIBBBBB', body)
        elif kind == b'IDAT':
            idat.append(body)
        elif kind == b'PLTE':
            plte = body
        elif kind == b'tRNS':
            trns = body
    if header is None:
        raise PngError('png_corrupt', 'missing IHDR chunk')
    w, h, depth, ctype, _comp, _filt, interlace = header
    if depth != 8 or ctype not in CHANNELS:
        raise PngError('png_unsupported', f'{depth}-bit {COLOR_TYPES.get(ctype, "unknown")} not supported')
    if interlace:
        raise PngError('png_interlaced', 'interlaced PNG is not supported')
    try:
        raw = zlib.decompress(b''.join(idat))
    except zlib.error as e:
        raise PngError('png_corrupt', 'IDAT decompress failed: ' + str(e)) from None
    bpp = CHANNELS[ctype]
    stride = w * bpp
    if len(raw) != h * (stride + 1):
        raise PngError('png_corrupt', 'pixel data length does not match IHDR size')
    out = bytearray(w * h * 4)
    prev = bytearray(stride)
    for y in range(h):
        base = y * (stride + 1)
        ftype = raw[base]
        line = bytearray(raw[base + 1:base + 1 + stride])
        for i in range(stride):
            left = line[i - bpp] if i >= bpp else 0
            up_left = prev[i - bpp] if i >= bpp else 0
            if ftype == 0:
                break
            pred = (0, left, prev[i], (left + prev[i]) >> 1, _paeth(left, prev[i], up_left))[ftype] if ftype < 5 else None
            if pred is None:
                raise PngError('png_corrupt', f'unknown filter type {ftype} on row {y}')
            line[i] = (line[i] + pred) & 255
        prev = line
        for x in range(w):
            o, s = (y * w + x) * 4, x * bpp
            if ctype == 6:
                out[o:o + 4] = line[s:s + 4]
            elif ctype == 2:
                rgb = bytes(line[s:s + 3])
                a = 0 if len(trns) == 6 and rgb == bytes(trns[1::2]) else 255
                out[o:o + 4] = rgb + bytes((a,))
            elif ctype == 3:
                i = line[s]
                if 3 * i + 3 > len(plte):
                    raise PngError('png_corrupt', f'palette index {i} out of range')
                out[o:o + 4] = plte[3 * i:3 * i + 3] + bytes((trns[i] if i < len(trns) else 255,))
            elif ctype == 4:
                out[o:o + 4] = bytes((line[s], line[s], line[s], line[s + 1]))
            else:
                a = 0 if len(trns) == 2 and line[s] == trns[1] else 255
                out[o:o + 4] = bytes((line[s], line[s], line[s], a))
    return w, h, out


def _filter_row(ftype, line, prev, bpp):
    if ftype == 0:
        return bytes(line)
    out = bytearray(len(line))
    for i in range(len(line)):
        left = line[i - bpp] if i >= bpp else 0
        up = prev[i]
        up_left = prev[i - bpp] if i >= bpp else 0
        pred = (0, left, up, (left + up) >> 1, _paeth(left, up, up_left))[ftype]
        out[i] = (line[i] - pred) & 255
    return bytes(out)


def encode_rgba(w, h, pixels, filter_type=0, color_type=6):
    """Encode RGBA pixels. filter_type/color_type exist so tests can build edge cases."""
    stride, bpp = w * 4, 4
    if len(pixels) != h * stride:
        raise ValueError('pixel buffer size mismatch')
    if color_type == 2:
        rgb = bytearray()
        for i in range(0, len(pixels), 4):
            rgb += pixels[i:i + 3]
        pixels, stride, bpp = rgb, w * 3, 3
    rows = []
    prev = bytes(stride)
    for y in range(h):
        line = pixels[y * stride:(y + 1) * stride]
        rows.append(bytes([filter_type]) + _filter_row(filter_type, line, prev, bpp))
        prev = line

    def chunk(kind, body):
        return struct.pack('>I', len(body)) + kind + body + struct.pack('>I', zlib.crc32(kind + body))

    ihdr = struct.pack('>IIBBBBB', w, h, 8, color_type, 0, 0, 0)
    return SIGNATURE + chunk(b'IHDR', ihdr) + chunk(b'IDAT', zlib.compress(b''.join(rows), 6)) + chunk(b'IEND', b'')


def write_rgba(path, w, h, pixels, **kw):
    with open(path, 'wb') as f:
        f.write(encode_rgba(w, h, pixels, **kw))
