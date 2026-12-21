import std.strbuf
import std.compress
import std.image
import std.fmath
import std.binpack
import diff_util

model ImgData:
    ok: int
    w: int
    h: int
    err: string
    rgb: vector[int]

fn _u32_be(&b: vector[int], off: int) -> int:
    return (b[off] << 24) | (b[off + 1] << 16) | (b[off + 2] << 8) | b[off + 3]

fn _u32_le(&b: vector[int], off: int) -> int:
    return b[off] | (b[off + 1] << 8) | (b[off + 2] << 16) | (b[off + 3] << 24)

fn _u16_le(&b: vector[int], off: int) -> int:
    return b[off] | (b[off + 1] << 8)

fn _paeth(a: int, b: int, c: int) -> int:
    var p = a + b - c
    var pa = p - a
    if pa < 0:
        pa = -pa
    var pb = p - b
    if pb < 0:
        pb = -pb
    var pc = p - c
    if pc < 0:
        pc = -pc
    if pa <= pb and pa <= pc:
        return a
    if pb <= pc:
        return b
    return c

fn _decode_png(&b: vector[int]) -> ImgData:
    var empty: vector[int] = []
    var n = b.len()
    if n < 33:
        return ImgData(0, 0, 0, "PNG too small", empty)
    if b[0] != 137 or b[1] != 80 or b[2] != 78 or b[3] != 71:
        return ImgData(0, 0, 0, "Invalid PNG signature", empty)

    var w = 0
    var h = 0
    var bit_depth = 8
    var color_type = 2
    var idat: vector[int] = []
    var plte: vector[int] = []

    var pos = 8
    while pos + 12 <= n:
        var clen = _u32_be(&b, pos)
        var c0 = b[pos + 4]
        var c1 = b[pos + 5]
        var c2 = b[pos + 6]
        var c3 = b[pos + 7]
        var data_off = pos + 8
        if data_off + clen + 4 > n:
            pos = n
        else:
            if c0 == 73 and c1 == 72 and c2 == 68 and c3 == 82:
                // IHDR
                w = _u32_be(&b, data_off)
                h = _u32_be(&b, data_off + 4)
                bit_depth = b[data_off + 8]
                color_type = b[data_off + 9]
            elif c0 == 80 and c1 == 76 and c2 == 84 and c3 == 69:
                // PLTE
                var k = 0
                while k < clen:
                    plte.push(b[data_off + k])
                    k = k + 1
            elif c0 == 73 and c1 == 68 and c2 == 65 and c3 == 84:
                // IDAT
                var k2 = 0
                while k2 < clen:
                    idat.push(b[data_off + k2])
                    k2 = k2 + 1
            elif c0 == 73 and c1 == 69 and c2 == 78 and c3 == 68:
                // IEND
                pos = n
            pos = data_off + clen + 4

    if w <= 0 or h <= 0 or idat.len() < 6:
        return ImgData(0, 0, 0, "Missing IHDR or IDAT", empty)
    if bit_depth != 8:
        return ImgData(0, 0, 0, "Only 8-bit PNG supported", empty)

    // Strip 2-byte zlib header and decompress DEFLATE stream
    var zbody: vector[int] = []
    var zi = 2
    while zi < idat.len():
        zbody.push(idat[zi])
        zi = zi + 1
    var raw = deflate_decompress(&zbody)

    var bpp = 3
    if color_type == 0:
        bpp = 1
    elif color_type == 2:
        bpp = 3
    elif color_type == 3:
        bpp = 1
    elif color_type == 4:
        bpp = 2
    elif color_type == 6:
        bpp = 4
    else:
        return ImgData(0, 0, 0, "Unsupported PNG color type", empty)

    var stride = w * bpp
    var need = h * (1 + stride)
    if raw.len() < need:
        return ImgData(0, 0, 0, "Truncated PNG scanlines", empty)

    var recon: vector[int] = []
    var r_tot = h * stride
    var z = 0
    while z < r_tot:
        recon.push(0)
        z = z + 1

    var y = 0
    while y < h:
        var row_in = y * (1 + stride)
        var ftype = raw[row_in]
        var row_out = y * stride
        var x = 0
        while x < stride:
            var filt = raw[row_in + 1 + x]
            var left = 0
            if x >= bpp:
                left = recon[row_out + x - bpp]
            var up = 0
            if y > 0:
                up = recon[(y - 1) * stride + x]
            var up_left = 0
            if y > 0 and x >= bpp:
                up_left = recon[(y - 1) * stride + x - bpp]

            var val = filt
            if ftype == 1:
                val = filt + left
            elif ftype == 2:
                val = filt + up
            elif ftype == 3:
                val = filt + ((left + up) / 2)
            elif ftype == 4:
                val = filt + _paeth(left, up, up_left)
            recon[row_out + x] = val & 255
            x = x + 1
        y = y + 1

    var rgb: vector[int] = []
    var py = 0
    while py < h:
        var px = 0
        while px < w:
            var idx = py * stride + px * bpp
            if color_type == 2:
                rgb.push(recon[idx])
                rgb.push(recon[idx + 1])
                rgb.push(recon[idx + 2])
            elif color_type == 6:
                rgb.push(recon[idx])
                rgb.push(recon[idx + 1])
                rgb.push(recon[idx + 2])
            elif color_type == 0 or color_type == 4:
                var g = recon[idx]
                rgb.push(g)
                rgb.push(g)
                rgb.push(g)
            elif color_type == 3:
                var pi = recon[idx] * 3
                if pi + 2 < plte.len():
                    rgb.push(plte[pi])
                    rgb.push(plte[pi + 1])
                    rgb.push(plte[pi + 2])
                else:
                    rgb.push(0)
                    rgb.push(0)
                    rgb.push(0)
            px = px + 1
        py = py + 1

    return ImgData(1, w, h, "", rgb)

fn _decode_bmp(&b: vector[int]) -> ImgData:
    var empty: vector[int] = []
    if b.len() < 54 or b[0] != 66 or b[1] != 77:
        return ImgData(0, 0, 0, "Invalid BMP", empty)
    var pix_off = _u32_le(&b, 10)
    var w = _u32_le(&b, 18)
    var h_raw = _u32_le(&b, 22)
    var top_down = 0
    var h = h_raw
    if h_raw < 0:
        h = -h_raw
        top_down = 1
    var bpp_bits = _u16_le(&b, 28)
    if w <= 0 or h <= 0 or (bpp_bits != 24 and bpp_bits != 32):
        return ImgData(0, 0, 0, "Only 24/32-bit BMP supported", empty)
    var bypp = bpp_bits / 8
    var row_stride = ((w * bypp + 3) / 4) * 4
    var rgb: vector[int] = []
    var y = 0
    while y < h:
        var src_y = h - 1 - y
        if top_down == 1:
            src_y = y
        var row_off = pix_off + src_y * row_stride
        var x = 0
        while x < w:
            var p = row_off + x * bypp
            if p + 2 < b.len():
                rgb.push(b[p + 2])
                rgb.push(b[p + 1])
                rgb.push(b[p])
            else:
                rgb.push(0)
                rgb.push(0)
                rgb.push(0)
            x = x + 1
        y = y + 1
    return ImgData(1, w, h, "", rgb)

fn _decode_ppm(&b: vector[int]) -> ImgData:
    var empty: vector[int] = []
    if b.len() < 10 or b[0] != 80 or (b[1] != 54 and b[1] != 53):
        return ImgData(0, 0, 0, "Invalid PPM/PGM", empty)
    var is_gray = 0
    if b[1] == 53:
        is_gray = 1
    var pos = 2
    var nums: vector[int] = []
    while pos < b.len() and nums.len() < 3:
        var c = b[pos]
        if c == 32 or c == 9 or c == 10 or c == 13:
            pos = pos + 1
        elif c == 35:
            while pos < b.len() and b[pos] != 10:
                pos = pos + 1
        elif c >= 48 and c <= 57:
            var v = 0
            while pos < b.len() and b[pos] >= 48 and b[pos] <= 57:
                v = v * 10 + (b[pos] - 48)
                pos = pos + 1
            nums.push(v)
        else:
            pos = pos + 1
    if nums.len() < 3:
        return ImgData(0, 0, 0, "Bad PPM header", empty)
    // Skip single whitespace after maxval
    if pos < b.len():
        pos = pos + 1
    var w = nums[0]
    var h = nums[1]
    var rgb: vector[int] = []
    var total = w * h
    var i = 0
    if is_gray == 1:
        while i < total and pos + i < b.len():
            var g = b[pos + i]
            rgb.push(g)
            rgb.push(g)
            rgb.push(g)
            i = i + 1
    else:
        while i < total and pos + i * 3 + 2 < b.len():
            rgb.push(b[pos + i * 3])
            rgb.push(b[pos + i * 3 + 1])
            rgb.push(b[pos + i * 3 + 2])
            i = i + 1
    return ImgData(1, w, h, "", rgb)

fn _load_image(path: string) -> ImgData:
    var b = d_read_bytes(path)
    var empty: vector[int] = []
    if b.len() < 8:
        return ImgData(0, 0, 0, "Empty or unreadable image", empty)
    if b[0] == 137 and b[1] == 80 and b[2] == 78 and b[3] == 71:
        return _decode_png(&b)
    if b[0] == 66 and b[1] == 77:
        return _decode_bmp(&b)
    if b[0] == 80 and (b[1] == 54 or b[1] == 53):
        return _decode_ppm(&b)
    return ImgData(0, 0, 0, "Unsupported image format (use PNG, BMP, or PPM/PGM)", empty)

fn diff_image_files(path_a: string, path_b: string, opts: DiffOpts) -> DiffResult:
    var ia = _load_image(path_a)
    var ib = _load_image(path_b)

    var term_sb = strbuf_new(512)
    var html_sb = strbuf_new(512)
    var bold = d_ansi(opts.color, "1")
    var red = d_ansi(opts.color, "31")
    var grn = d_ansi(opts.color, "32")
    var ylw = d_ansi(opts.color, "33")
    var rst = d_ansi(opts.color, "0")

    if ia.ok == 0 or ib.ok == 0:
        var err_msg = ""
        if ia.ok == 0:
            err_msg = path_a + ": " + ia.err
        else:
            err_msg = path_b + ": " + ib.err
        strbuf_push(&term_sb, red + "Image Error: " + err_msg + rst + "\n")
        strbuf_push(&html_sb, "<div class=\"badge err\">" + d_html_escape(err_msg) + "</div>")
        var jerr = "{\"mode\":\"image\",\"identical\":false,\"error\":" + d_json_escape(err_msg) + "}"
        var rerr = DiffResult("image", 0, 0, 0, 1, strbuf_finish(&term_sb), strbuf_finish(&html_sb), jerr, err_msg)
        strbuf_free(&term_sb)
        strbuf_free(&html_sb)
        return rerr

    if ia.w != ib.w or ia.h != ib.h:
        var dim_msg = "Dimension mismatch: " + str(ia.w) + "x" + str(ia.h) + " vs " + str(ib.w) + "x" + str(ib.h)
        strbuf_push(&term_sb, red + "Image Diff: " + dim_msg + rst + "\n")
        strbuf_push(&html_sb, "<div class=\"badge err\">" + d_html_escape(dim_msg) + "</div>")
        var jdim = "{\"mode\":\"image\",\"identical\":false,\"dimension_mismatch\":true,\"summary\":" + d_json_escape(dim_msg) + "}"
        var rdim = DiffResult("image", 0, 0, 0, 1, strbuf_finish(&term_sb), strbuf_finish(&html_sb), jdim, dim_msg)
        strbuf_free(&term_sb)
        strbuf_free(&html_sb)
        return rdim

    var total_px = ia.w * ia.h
    var changed_px = 0
    var max_delta = 0
    var sum_abs = 0
    var sum_sq = 0

    var want_img = 0
    if len(opts.out_img_path) > 0:
        want_img = 1
    var out_bb = binbuf_new(16)
    if want_img == 1:
        binbuf_ensure(&out_bb, total_px * 3 + 16)

    var p = 0
    while p < total_px:
        var idx = p * 3
        var r1 = ia.rgb[idx]
        var g1 = ia.rgb[idx + 1]
        var b1 = ia.rgb[idx + 2]
        var r2 = ib.rgb[idx]
        var g2 = ib.rgb[idx + 1]
        var b2 = ib.rgb[idx + 2]

        var dr = r1 - r2
        if dr < 0:
            dr = -dr
        var dg = g1 - g2
        if dg < 0:
            dg = -dg
        var db = b1 - b2
        if db < 0:
            db = -db

        var md = dr
        if dg > md:
            md = dg
        if db > md:
            md = db

        if md > max_delta:
            max_delta = md
        sum_abs = sum_abs + dr + dg + db
        sum_sq = sum_sq + dr * dr + dg * dg + db * db

        var is_diff = 0
        if md > opts.threshold:
            changed_px = changed_px + 1
            is_diff = 1

        if want_img == 1:
            if is_diff == 1:
                binbuf_push_u8(&out_bb, 255)
                binbuf_push_u8(&out_bb, 20)
                binbuf_push_u8(&out_bb, 147)
            else:
                var luma = (r1 * 299 + g1 * 587 + b1 * 114) / 3000
                binbuf_push_u8(&out_bb, luma)
                binbuf_push_u8(&out_bb, luma)
                binbuf_push_u8(&out_bb, luma)
        p = p + 1

    if want_img == 1:
        image_write_png_rgb(opts.out_img_path, ia.w, ia.h, out_bb.buf)
    binbuf_free(out_bb)

    var identical = 0
    if changed_px == 0:
        identical = 1

    var pct_x100 = 0
    if total_px > 0:
        pct_x100 = (changed_px * 10000) / total_px
    var pct_int = pct_x100 / 100
    var pct_dec = pct_x100 % 100

    var mae_x100 = 0
    if total_px > 0:
        mae_x100 = (sum_abs * 100) / (total_px * 3)
    var mae_int = mae_x100 / 100
    var mae_dec = mae_x100 % 100

    var pct_str = str(pct_int) + "."
    if pct_dec < 10:
        pct_str = pct_str + "0"
    pct_str = pct_str + str(pct_dec) + "%"

    var mae_str = str(mae_int) + "."
    if mae_dec < 10:
        mae_str = mae_str + "0"
    mae_str = mae_str + str(mae_dec)

    var psnr_str = "inf"
    if sum_sq > 0:
        var mse = to_float(sum_sq) / to_float(total_px * 3)
        var psnr = 10.0 * log10(65025.0 / mse)
        var psnr_x100 = to_int(psnr * 100.0)
        var pi = psnr_x100 / 100
        var pd = psnr_x100 % 100
        if pd < 0:
            pd = -pd
        psnr_str = str(pi) + "."
        if pd < 10:
            psnr_str = psnr_str + "0"
        psnr_str = psnr_str + str(pd) + " dB"

    var summary = str(changed_px) + "/" + str(total_px) + " px changed (" + pct_str + "), max_delta=" + str(max_delta) + ", PSNR=" + psnr_str

    if identical == 0:
        strbuf_push(&term_sb, bold + "Image Pixel Diff: " + path_a + " vs " + path_b + rst + "\n")
        strbuf_push(&term_sb, "  Dimensions : " + str(ia.w) + "x" + str(ia.h) + " (" + str(total_px) + " px)\n")
        strbuf_push(&term_sb, "  Changed    : " + ylw + str(changed_px) + " px (" + pct_str + ")" + rst + "\n")
        strbuf_push(&term_sb, "  Max Delta  : " + str(max_delta) + " (threshold=" + str(opts.threshold) + ")\n")
        strbuf_push(&term_sb, "  MAE / PSNR : " + mae_str + " / " + psnr_str + "\n")
        if len(opts.out_img_path) > 0:
            strbuf_push(&term_sb, "  Diff Image : " + grn + opts.out_img_path + rst + "\n")

    strbuf_push(&html_sb, "<table class=\"diff-tbl\"><thead><tr><th>Metric</th><th>Value</th></tr></thead><tbody>")
    strbuf_push(&html_sb, "<tr><td>Dimensions</td><td>" + str(ia.w) + "x" + str(ia.h) + "</td></tr>")
    strbuf_push(&html_sb, "<tr><td>Changed Pixels</td><td>" + str(changed_px) + " (" + pct_str + ")</td></tr>")
    strbuf_push(&html_sb, "<tr><td>Max Delta</td><td>" + str(max_delta) + "</td></tr>")
    strbuf_push(&html_sb, "<tr><td>MAE</td><td>" + mae_str + "</td></tr>")
    strbuf_push(&html_sb, "<tr><td>PSNR</td><td>" + psnr_str + "</td></tr>")
    strbuf_push(&html_sb, "</tbody></table>")

    var jsb = strbuf_new(256)
    strbuf_push(&jsb, "{\"mode\":\"image\",\"identical\":")
    if identical == 1:
        strbuf_push(&jsb, "true")
    else:
        strbuf_push(&jsb, "false")
    strbuf_push(&jsb, ",\"width\":")
    strbuf_push_int(&jsb, ia.w)
    strbuf_push(&jsb, ",\"height\":")
    strbuf_push_int(&jsb, ia.h)
    strbuf_push(&jsb, ",\"changed_pixels\":")
    strbuf_push_int(&jsb, changed_px)
    strbuf_push(&jsb, ",\"max_delta\":")
    strbuf_push_int(&jsb, max_delta)
    strbuf_push(&jsb, ",\"summary\":")
    strbuf_push(&jsb, d_json_escape(summary))
    strbuf_push(&jsb, "}")

    var res = DiffResult("image", identical, 0, 0, changed_px, strbuf_finish(&term_sb), strbuf_finish(&html_sb), strbuf_finish(&jsb), summary)
    strbuf_free(&term_sb)
    strbuf_free(&html_sb)
    strbuf_free(&jsb)
    return res
