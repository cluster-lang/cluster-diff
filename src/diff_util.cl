import std.strbuf
import std.fs
import std.sys
import std.io
import std.binpack

model DiffOpts:
    mode: string
    color: int
    context_lines: int
    ignore_ws: int
    ignore_blank: int
    ignore_case: int
    side_by_side: int
    word_diff: int
    stat_only: int
    quiet: int
    json_out: int
    html_path: string
    out_img_path: string
    key_col: string
    ignore_keys: vector[string]
    threshold: int

model DiffResult:
    kind: string
    identical: int
    added: int
    removed: int
    modified: int
    terminal_out: string
    html_body: string
    json_out: string
    summary: string

fn d_default_opts() -> DiffOpts:
    var ik: vector[string] = []
    return DiffOpts("auto", 1, 3, 0, 0, 0, 0, 1, 0, 0, 0, "", "", "", ik, 0)

fn d_to_lower(s: string) -> string:
    var n = len(s)
    var sb = strbuf_new(n + 4)
    var i = 0
    while i < n:
        var c = byte_at(s, i)
        if c >= 65 and c <= 90:
            strbuf_push_char(&sb, c + 32)
        else:
            strbuf_push_char(&sb, c)
        i = i + 1
    var out = strbuf_finish(&sb)
    strbuf_free(&sb)
    return out

fn d_ends_with(s: string, suf: string) -> int:
    var ns = len(s)
    var nf = len(suf)
    if nf > ns:
        return 0
    var i = 0
    while i < nf:
        if byte_at(s, ns - nf + i) != byte_at(suf, i):
            return 0
        i = i + 1
    return 1

fn d_starts_with(s: string, pre: string) -> int:
    var ns = len(s)
    var np = len(pre)
    if np > ns:
        return 0
    var i = 0
    while i < np:
        if byte_at(s, i) != byte_at(pre, i):
            return 0
        i = i + 1
    return 1

fn d_trim(s: string) -> string:
    var n = len(s)
    var a = 0
    while a < n:
        var ca = byte_at(s, a)
        if ca != 32 and ca != 9 and ca != 13 and ca != 10:
            break
        a = a + 1
    var b = n
    while b > a:
        var cb = byte_at(s, b - 1)
        if cb != 32 and cb != 9 and cb != 13 and cb != 10:
            break
        b = b - 1
    if a == 0 and b == n:
        return s
    var sb = strbuf_new(b - a + 1)
    var i = a
    while i < b:
        strbuf_push_char(&sb, byte_at(s, i))
        i = i + 1
    var out = strbuf_finish(&sb)
    strbuf_free(&sb)
    return out

fn d_split_lines(s: string) -> vector[string]:
    var lines: vector[string] = []
    var n = len(s)
    if n == 0:
        return lines
    var sb = strbuf_new(128)
    var i = 0
    while i < n:
        var c = byte_at(s, i)
        if c == 10:
            lines.push(strbuf_finish(&sb))
            strbuf_clear(&sb)
        elif c == 13:
            if i + 1 < n and byte_at(s, i + 1) == 10:
                i = i + 1
            lines.push(strbuf_finish(&sb))
            strbuf_clear(&sb)
        else:
            strbuf_push_char(&sb, c)
        i = i + 1
    if sb.len > 0 or (n > 0 and byte_at(s, n - 1) != 10 and byte_at(s, n - 1) != 13):
        lines.push(strbuf_finish(&sb))
    strbuf_free(&sb)
    return lines

fn d_html_escape(s: string) -> string:
    var n = len(s)
    var sb = strbuf_new(n + 16)
    var i = 0
    while i < n:
        var c = byte_at(s, i)
        if c == 38:
            strbuf_push(&sb, "&amp;")
        elif c == 60:
            strbuf_push(&sb, "&lt;")
        elif c == 62:
            strbuf_push(&sb, "&gt;")
        elif c == 34:
            strbuf_push(&sb, "&quot;")
        else:
            strbuf_push_char(&sb, c)
        i = i + 1
    var out = strbuf_finish(&sb)
    strbuf_free(&sb)
    return out

fn d_json_escape(s: string) -> string:
    var n = len(s)
    var sb = strbuf_new(n + 16)
    strbuf_push_char(&sb, 34)
    var i = 0
    while i < n:
        var c = byte_at(s, i)
        if c == 34:
            strbuf_push(&sb, "\\\"")
        elif c == 92:
            strbuf_push(&sb, "\\\\")
        elif c == 10:
            strbuf_push(&sb, "\\n")
        elif c == 13:
            strbuf_push(&sb, "\\r")
        elif c == 9:
            strbuf_push(&sb, "\\t")
        elif c < 32:
            strbuf_push(&sb, " ")
        else:
            strbuf_push_char(&sb, c)
        i = i + 1
    strbuf_push_char(&sb, 34)
    var out = strbuf_finish(&sb)
    strbuf_free(&sb)
    return out

fn d_truncate_pad(s: string, width: int) -> string:
    var n = len(s)
    var sb = strbuf_new(width + 4)
    if n <= width:
        strbuf_push(&sb, s)
        var i = n
        while i < width:
            strbuf_push_char(&sb, 32)
            i = i + 1
    else:
        var i = 0
        while i < width - 1:
            var c = byte_at(s, i)
            if c == 9:
                c = 32
            strbuf_push_char(&sb, c)
            i = i + 1
        strbuf_push_char(&sb, 126)
    var out = strbuf_finish(&sb)
    strbuf_free(&sb)
    return out

fn d_ansi(color: int, code: string) -> string:
    if color == 0:
        return ""
    var sb = strbuf_new(16)
    strbuf_push_char(&sb, 27)
    strbuf_push_char(&sb, 91)
    strbuf_push(&sb, code)
    strbuf_push_char(&sb, 109)
    var out = strbuf_finish(&sb)
    strbuf_free(&sb)
    return out

fn d_detect_mode(path_a: string, path_b: string, explicit_mode: string) -> string:
    if explicit_mode != "auto" and len(explicit_mode) > 0:
        return explicit_mode
    var la = d_to_lower(path_a)
    var lb = d_to_lower(path_b)
    if d_ends_with(la, ".json") == 1 or d_ends_with(lb, ".json") == 1:
        return "json"
    if d_ends_with(la, ".yaml") == 1 or d_ends_with(la, ".yml") == 1 or d_ends_with(lb, ".yaml") == 1 or d_ends_with(lb, ".yml") == 1:
        return "yaml"
    if d_ends_with(la, ".csv") == 1 or d_ends_with(la, ".tsv") == 1 or d_ends_with(lb, ".csv") == 1 or d_ends_with(lb, ".tsv") == 1:
        return "csv"
    if d_ends_with(la, ".png") == 1 or d_ends_with(la, ".bmp") == 1 or d_ends_with(la, ".ppm") == 1 or d_ends_with(la, ".pgm") == 1:
        return "image"
    if d_ends_with(lb, ".png") == 1 or d_ends_with(lb, ".bmp") == 1 or d_ends_with(lb, ".ppm") == 1 or d_ends_with(lb, ".pgm") == 1:
        return "image"
    if d_ends_with(la, ".pdf") == 1 or d_ends_with(lb, ".pdf") == 1:
        return "pdf"
    return "text"

fn d_read_bytes(path: string) -> vector[int]:
    var out: vector[int] = []
    var b = binbuf_from_file(path)
    if b.buf == null or b.len <= 0:
        binbuf_free(b)
        return out
    var i = 0
    while i < b.len:
        out.push(bin_read_u8(b.buf, i))
        i = i + 1
    binbuf_free(b)
    return out

fn d_str_contains(hay: string, needle: string) -> int:
    var nh = len(hay)
    var nn = len(needle)
    if nn == 0:
        return 1
    if nn > nh:
        return 0
    var i = 0
    while i <= nh - nn:
        var j = 0
        var ok = 1
        while j < nn:
            if byte_at(hay, i + j) != byte_at(needle, j):
                ok = 0
                j = nn
            j = j + 1
        if ok == 1:
            return 1
        i = i + 1
    return 0

fn d_vec_contains(&v: vector[string], s: string) -> int:
    var i = 0
    var n = v.len()
    while i < n:
        if v[i] == s:
            return 1
        i = i + 1
    return 0
