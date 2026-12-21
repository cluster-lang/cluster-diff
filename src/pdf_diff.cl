import std.strbuf
import std.compress
import diff_util
import text_diff

fn _pdf_bytes_to_str(&b: vector[int], start: int, end_idx: int) -> string:
    var sb = strbuf_new(end_idx - start + 4)
    var i = start
    while i < end_idx:
        strbuf_push_char(&sb, b[i])
        i = i + 1
    var out = strbuf_finish(&sb)
    strbuf_free(&sb)
    return out

fn _pdf_find_bytes(&b: vector[int], pat: string, start: int) -> int:
    var n = b.len()
    var np = len(pat)
    if np == 0 or start + np > n:
        return -1
    var i = start
    while i <= n - np:
        var ok = 1
        var j = 0
        while j < np:
            if b[i + j] != byte_at(pat, j):
                ok = 0
                j = np
            j = j + 1
        if ok == 1:
            return i
        i = i + 1
    return -1

fn _pdf_extract_text_from_stream(stream_str: string) -> string:
    var n = len(stream_str)
    var sb = strbuf_new(n / 2 + 16)
    var i = 0
    while i < n:
        var c = byte_at(stream_str, i)
        if c == 40:
            // '(' literal string inside PDF content stream
            i = i + 1
            var depth = 1
            var txt = strbuf_new(64)
            while i < n and depth > 0:
                var ch = byte_at(stream_str, i)
                if ch == 92 and i + 1 < n:
                    var nx = byte_at(stream_str, i + 1)
                    if nx == 110:
                        strbuf_push_char(&txt, 10)
                    elif nx == 114:
                        strbuf_push_char(&txt, 13)
                    elif nx == 116:
                        strbuf_push_char(&txt, 9)
                    else:
                        strbuf_push_char(&txt, nx)
                    i = i + 2
                elif ch == 40:
                    depth = depth + 1
                    strbuf_push_char(&txt, ch)
                    i = i + 1
                elif ch == 41:
                    depth = depth - 1
                    if depth > 0:
                        strbuf_push_char(&txt, ch)
                    i = i + 1
                else:
                    strbuf_push_char(&txt, ch)
                    i = i + 1
            var s_part = strbuf_finish(&txt)
            strbuf_free(&txt)
            if len(s_part) > 0:
                strbuf_push(&sb, s_part)
        elif c == 84:
            // Check Td / TD / T* / Tm / Tj / TJ
            if i + 1 < n:
                var c2 = byte_at(stream_str, i + 1)
                if c2 == 100 or c2 == 68 or c2 == 42 or c2 == 109:
                    strbuf_push_char(&sb, 10)
                elif c2 == 106:
                    strbuf_push_char(&sb, 32)
            i = i + 1
        elif c == 69 and i + 1 < n and byte_at(stream_str, i + 1) == 84:
            // ET
            strbuf_push_char(&sb, 10)
            i = i + 2
        else:
            i = i + 1
    var out = strbuf_finish(&sb)
    strbuf_free(&sb)
    return d_trim(out)

fn _pdf_extract_pages(path: string) -> vector[string]:
    var pages: vector[string] = []
    var b = d_read_bytes(path)
    if b.len() < 16:
        return pages

    var pos = 0
    while pos < b.len():
        var s_idx = _pdf_find_bytes(&b, "stream", pos)
        if s_idx < 0:
            pos = b.len()
        else:
            // Check preceding 256 bytes for /FlateDecode
            var look_start = s_idx - 256
            if look_start < 0:
                look_start = 0
            var dict_snip = _pdf_bytes_to_str(&b, look_start, s_idx)
            var is_flate = d_str_contains(dict_snip, "/FlateDecode")

            var data_start = s_idx + 6
            if data_start < b.len() and b[data_start] == 13:
                data_start = data_start + 1
            if data_start < b.len() and b[data_start] == 10:
                data_start = data_start + 1

            var e_idx = _pdf_find_bytes(&b, "endstream", data_start)
            if e_idx < 0:
                pos = b.len()
            else:
                var data_end = e_idx
                if data_end > data_start and b[data_end - 1] == 10:
                    data_end = data_end - 1
                if data_end > data_start and b[data_end - 1] == 13:
                    data_end = data_end - 1

                var stream_text = ""
                if is_flate == 1:
                    // Strip 2-byte zlib header if present
                    var zoff = data_start + 2
                    if zoff < data_end:
                        var zbuf: vector[int] = []
                        var k = zoff
                        while k < data_end:
                            zbuf.push(b[k])
                            k = k + 1
                        var raw = deflate_decompress(&zbuf)
                        stream_text = cmp_bytes_to_str(&raw)
                else:
                    stream_text = _pdf_bytes_to_str(&b, data_start, data_end)

                if d_str_contains(stream_text, "BT") == 1 or d_str_contains(stream_text, "Tj") == 1 or d_str_contains(stream_text, "TJ") == 1:
                    var extracted = _pdf_extract_text_from_stream(stream_text)
                    if len(extracted) > 0:
                        pages.push(extracted)
                pos = e_idx + 9
    return pages

fn diff_pdf_files(path_a: string, path_b: string, opts: DiffOpts) -> DiffResult:
    var pages_a = _pdf_extract_pages(path_a)
    var pages_b = _pdf_extract_pages(path_b)

    var na = pages_a.len()
    var nb = pages_b.len()
    var max_p = na
    if nb > max_p:
        max_p = nb

    var term_sb = strbuf_new(2048)
    var html_sb = strbuf_new(2048)
    var bold = d_ansi(opts.color, "1")
    var cyan = d_ansi(opts.color, "36")
    var rst = d_ansi(opts.color, "0")

    var total_added = 0
    var total_removed = 0
    var diff_pages = 0

    strbuf_push(&term_sb, bold + "PDF Page-by-Page Diff: " + path_a + " (" + str(na) + " pages) vs " + path_b + " (" + str(nb) + " pages)" + rst + "\n")

    var p = 0
    while p < max_p:
        var ta = ""
        if p < na:
            ta = pages_a[p]
        var tb = ""
        if p < nb:
            tb = pages_b[p]
        var lbl_a = path_a + "#page" + str(p + 1)
        var lbl_b = path_b + "#page" + str(p + 1)
        var pr = diff_text_strings(lbl_a, lbl_b, ta, tb, opts)
        if pr.identical == 0:
            diff_pages = diff_pages + 1
            total_added = total_added + pr.added
            total_removed = total_removed + pr.removed
            strbuf_push(&term_sb, cyan + "=== Page " + str(p + 1) + " ===" + rst + "\n")
            strbuf_push(&term_sb, pr.terminal_out)
            strbuf_push(&html_sb, "<h3>Page " + str(p + 1) + "</h3>" + pr.html_body)
        p = p + 1

    var identical = 0
    if na == nb and diff_pages == 0:
        identical = 1
        strbuf_clear(&term_sb)
        strbuf_push(&html_sb, "<div class=\"badge ok\">PDFs are textually identical (" + str(na) + " pages)</div>")

    var summary = str(diff_pages) + "/" + str(max_p) + " pages differ (+" + str(total_added) + " -" + str(total_removed) + " lines)"

    var jsb = strbuf_new(256)
    strbuf_push(&jsb, "{\"mode\":\"pdf\",\"identical\":")
    if identical == 1:
        strbuf_push(&jsb, "true")
    else:
        strbuf_push(&jsb, "false")
    strbuf_push(&jsb, ",\"pages_a\":")
    strbuf_push_int(&jsb, na)
    strbuf_push(&jsb, ",\"pages_b\":")
    strbuf_push_int(&jsb, nb)
    strbuf_push(&jsb, ",\"diff_pages\":")
    strbuf_push_int(&jsb, diff_pages)
    strbuf_push(&jsb, ",\"added\":")
    strbuf_push_int(&jsb, total_added)
    strbuf_push(&jsb, ",\"removed\":")
    strbuf_push_int(&jsb, total_removed)
    strbuf_push(&jsb, ",\"summary\":")
    strbuf_push(&jsb, d_json_escape(summary))
    strbuf_push(&jsb, "}")

    var res = DiffResult("pdf", identical, total_added, total_removed, diff_pages, strbuf_finish(&term_sb), strbuf_finish(&html_sb), strbuf_finish(&jsb), summary)
    strbuf_free(&term_sb)
    strbuf_free(&html_sb)
    strbuf_free(&jsb)
    return res
