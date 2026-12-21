import std.strbuf
import std.fs
import diff_util

fn _norm_line(s: string, ignore_ws: int, ignore_case: int) -> string:
    var n = len(s)
    if ignore_ws == 0 and ignore_case == 0:
        return s
    var sb = strbuf_new(n + 2)
    var i = 0
    var prev_sp = 0
    while i < n:
        var c = byte_at(s, i)
        if ignore_ws == 1 and (c == 32 or c == 9 or c == 13):
            if prev_sp == 0 and sb.len > 0:
                strbuf_push_char(&sb, 32)
                prev_sp = 1
        else:
            prev_sp = 0
            if ignore_case == 1 and c >= 65 and c <= 90:
                c = c + 32
            strbuf_push_char(&sb, c)
        i = i + 1
    var out = strbuf_finish(&sb)
    strbuf_free(&sb)
    if ignore_ws == 1:
        return d_trim(out)
    return out

fn _inline_char_diff(a: string, b: string, color: int) -> vector[string]:
    var na = len(a)
    var nb = len(b)
    var pre = 0
    while pre < na and pre < nb and byte_at(a, pre) == byte_at(b, pre):
        pre = pre + 1
    var suf = 0
    while (pre + suf) < na and (pre + suf) < nb and byte_at(a, na - 1 - suf) == byte_at(b, nb - 1 - suf):
        suf = suf + 1

    var red = d_ansi(color, "31")
    var red_hl = d_ansi(color, "1;4;31")
    var grn = d_ansi(color, "32")
    var grn_hl = d_ansi(color, "1;4;32")
    var rst = d_ansi(color, "0")

    var ta = strbuf_new(na + 32)
    var ha = strbuf_new(na + 48)
    strbuf_push(&ta, red)
    var i = 0
    while i < pre:
        var ch = byte_at(a, i)
        strbuf_push_char(&ta, ch)
        var cs = strbuf_new(2)
        strbuf_push_char(&cs, ch)
        strbuf_push(&ha, d_html_escape(strbuf_finish(&cs)))
        strbuf_free(&cs)
        i = i + 1
    if pre < na - suf:
        strbuf_push(&ta, red_hl)
        strbuf_push(&ha, "<del class=\"wd\">")
        while i < na - suf:
            var ch2 = byte_at(a, i)
            strbuf_push_char(&ta, ch2)
            var cs2 = strbuf_new(2)
            strbuf_push_char(&cs2, ch2)
            strbuf_push(&ha, d_html_escape(strbuf_finish(&cs2)))
            strbuf_free(&cs2)
            i = i + 1
        strbuf_push(&ta, rst)
        strbuf_push(&ta, red)
        strbuf_push(&ha, "</del>")
    while i < na:
        var ch3 = byte_at(a, i)
        strbuf_push_char(&ta, ch3)
        var cs3 = strbuf_new(2)
        strbuf_push_char(&cs3, ch3)
        strbuf_push(&ha, d_html_escape(strbuf_finish(&cs3)))
        strbuf_free(&cs3)
        i = i + 1
    strbuf_push(&ta, rst)
    var out_a_term = strbuf_finish(&ta)
    var out_a_html = strbuf_finish(&ha)
    strbuf_free(&ta)
    strbuf_free(&ha)

    var tb = strbuf_new(nb + 32)
    var hb = strbuf_new(nb + 48)
    strbuf_push(&tb, grn)
    var j = 0
    while j < pre:
        var cb = byte_at(b, j)
        strbuf_push_char(&tb, cb)
        var cbs = strbuf_new(2)
        strbuf_push_char(&cbs, cb)
        strbuf_push(&hb, d_html_escape(strbuf_finish(&cbs)))
        strbuf_free(&cbs)
        j = j + 1
    if pre < nb - suf:
        strbuf_push(&tb, grn_hl)
        strbuf_push(&hb, "<ins class=\"wi\">")
        while j < nb - suf:
            var cb2 = byte_at(b, j)
            strbuf_push_char(&tb, cb2)
            var cbs2 = strbuf_new(2)
            strbuf_push_char(&cbs2, cb2)
            strbuf_push(&hb, d_html_escape(strbuf_finish(&cbs2)))
            strbuf_free(&cbs2)
            j = j + 1
        strbuf_push(&tb, rst)
        strbuf_push(&tb, grn)
        strbuf_push(&hb, "</ins>")
    while j < nb:
        var cb3 = byte_at(b, j)
        strbuf_push_char(&tb, cb3)
        var cbs3 = strbuf_new(2)
        strbuf_push_char(&cbs3, cb3)
        strbuf_push(&hb, d_html_escape(strbuf_finish(&cbs3)))
        strbuf_free(&cbs3)
        j = j + 1
    strbuf_push(&tb, rst)
    var out_b_term = strbuf_finish(&tb)
    var out_b_html = strbuf_finish(&hb)
    strbuf_free(&tb)
    strbuf_free(&hb)
    var res_v: vector[string] = [out_a_term, out_b_term, out_a_html, out_b_html]
    return res_v

fn _compute_ops(&na_lines: vector[string], &nb_lines: vector[string], &ops: vector[int], &op_a: vector[int], &op_b: vector[int]):
    var n = na_lines.len()
    var m = nb_lines.len()
    var pre = 0
    while pre < n and pre < m and na_lines[pre] == nb_lines[pre]:
        pre = pre + 1
    var suf = 0
    while (pre + suf) < n and (pre + suf) < m and na_lines[n - 1 - suf] == nb_lines[m - 1 - suf]:
        suf = suf + 1

    var i = 0
    while i < pre:
        ops.push(0)
        op_a.push(i)
        op_b.push(i)
        i = i + 1

    var mn = n - pre - suf
    var mm = m - pre - suf
    if mn > 0 or mm > 0:
        if mn == 0:
            var k = 0
            while k < mm:
                ops.push(2)
                op_a.push(-1)
                op_b.push(pre + k)
                k = k + 1
        elif mm == 0:
            var k2 = 0
            while k2 < mn:
                ops.push(1)
                op_a.push(pre + k2)
                op_b.push(-1)
                k2 = k2 + 1
        elif mn * mm <= 4000000:
            var cols = mm + 1
            var dp: vector[int] = []
            var total = (mn + 1) * cols
            var z = 0
            while z < total:
                dp.push(0)
                z = z + 1
            var r = mn - 1
            while r >= 0:
                var c = mm - 1
                while c >= 0:
                    var idx = r * cols + c
                    if na_lines[pre + r] == nb_lines[pre + c]:
                        dp[idx] = dp[(r + 1) * cols + (c + 1)] + 1
                    else:
                        var v1 = dp[(r + 1) * cols + c]
                        var v2 = dp[r * cols + (c + 1)]
                        if v1 >= v2:
                            dp[idx] = v1
                        else:
                            dp[idx] = v2
                    c = c - 1
                r = r - 1
            var r2 = 0
            var c2 = 0
            while r2 < mn and c2 < mm:
                if na_lines[pre + r2] == nb_lines[pre + c2]:
                    ops.push(0)
                    op_a.push(pre + r2)
                    op_b.push(pre + c2)
                    r2 = r2 + 1
                    c2 = c2 + 1
                elif dp[(r2 + 1) * cols + c2] >= dp[r2 * cols + (c2 + 1)]:
                    ops.push(1)
                    op_a.push(pre + r2)
                    op_b.push(-1)
                    r2 = r2 + 1
                else:
                    ops.push(2)
                    op_a.push(-1)
                    op_b.push(pre + c2)
                    c2 = c2 + 1
            while r2 < mn:
                ops.push(1)
                op_a.push(pre + r2)
                op_b.push(-1)
                r2 = r2 + 1
            while c2 < mm:
                ops.push(2)
                op_a.push(-1)
                op_b.push(pre + c2)
                c2 = c2 + 1
        else:
            var k3 = 0
            while k3 < mn:
                ops.push(1)
                op_a.push(pre + k3)
                op_b.push(-1)
                k3 = k3 + 1
            k3 = 0
            while k3 < mm:
                ops.push(2)
                op_a.push(-1)
                op_b.push(pre + k3)
                k3 = k3 + 1

    var s = 0
    while s < suf:
        ops.push(0)
        op_a.push(n - suf + s)
        op_b.push(m - suf + s)
        s = s + 1

fn diff_text_strings(label_a: string, label_b: string, src_a: string, src_b: string, opts: DiffOpts) -> DiffResult:
    var raw_a = d_split_lines(src_a)
    var raw_b = d_split_lines(src_b)

    var lines_a: vector[string] = []
    var lines_b: vector[string] = []
    var norm_a: vector[string] = []
    var norm_b: vector[string] = []

    var i = 0
    while i < raw_a.len():
        var ln = raw_a[i]
        if opts.ignore_blank == 0 or len(d_trim(ln)) > 0:
            lines_a.push(ln)
            norm_a.push(_norm_line(ln, opts.ignore_ws, opts.ignore_case))
        i = i + 1
    i = 0
    while i < raw_b.len():
        var ln2 = raw_b[i]
        if opts.ignore_blank == 0 or len(d_trim(ln2)) > 0:
            lines_b.push(ln2)
            norm_b.push(_norm_line(ln2, opts.ignore_ws, opts.ignore_case))
        i = i + 1

    var ops: vector[int] = []
    var op_a: vector[int] = []
    var op_b: vector[int] = []
    _compute_ops(&norm_a, &norm_b, &ops, &op_a, &op_b)

    var nops = ops.len()
    var added = 0
    var removed = 0
    var k = 0
    while k < nops:
        if ops[k] == 1:
            removed = removed + 1
        elif ops[k] == 2:
            added = added + 1
        k = k + 1

    var identical = 0
    if added == 0 and removed == 0:
        identical = 1

    var term_sb = strbuf_new(2048)
    var html_sb = strbuf_new(2048)
    var cyan = d_ansi(opts.color, "36")
    var bold = d_ansi(opts.color, "1")
    var red = d_ansi(opts.color, "31")
    var grn = d_ansi(opts.color, "32")
    var dim = d_ansi(opts.color, "2")
    var rst = d_ansi(opts.color, "0")

    if identical == 1:
        strbuf_push(&html_sb, "<div class=\"badge ok\">Identical (0 differences)</div>")
    else:
        if opts.side_by_side == 1:
            strbuf_push(&term_sb, bold)
            strbuf_push(&term_sb, d_truncate_pad(label_a, 48))
            strbuf_push(&term_sb, " | ")
            strbuf_push(&term_sb, d_truncate_pad(label_b, 48))
            strbuf_push(&term_sb, rst)
            strbuf_push(&term_sb, "\n")
            var idx = 0
            while idx < nops:
                var op = ops[idx]
                if op == 0:
                    var la = lines_a[op_a[idx]]
                    var lb = lines_b[op_b[idx]]
                    strbuf_push(&term_sb, d_truncate_pad(la, 48))
                    strbuf_push(&term_sb, "   ")
                    strbuf_push(&term_sb, d_truncate_pad(lb, 48))
                    strbuf_push(&term_sb, "\n")
                elif op == 1 and idx + 1 < nops and ops[idx + 1] == 2:
                    var la2 = lines_a[op_a[idx]]
                    var lb2 = lines_b[op_b[idx + 1]]
                    strbuf_push(&term_sb, red)
                    strbuf_push(&term_sb, d_truncate_pad(la2, 48))
                    strbuf_push(&term_sb, rst)
                    strbuf_push(&term_sb, " | ")
                    strbuf_push(&term_sb, grn)
                    strbuf_push(&term_sb, d_truncate_pad(lb2, 48))
                    strbuf_push(&term_sb, rst)
                    strbuf_push(&term_sb, "\n")
                    idx = idx + 1
                elif op == 1:
                    strbuf_push(&term_sb, red)
                    strbuf_push(&term_sb, d_truncate_pad(lines_a[op_a[idx]], 48))
                    strbuf_push(&term_sb, rst)
                    strbuf_push(&term_sb, " <\n")
                else:
                    strbuf_push(&term_sb, d_truncate_pad("", 48))
                    strbuf_push(&term_sb, " > ")
                    strbuf_push(&term_sb, grn)
                    strbuf_push(&term_sb, d_truncate_pad(lines_b[op_b[idx]], 48))
                    strbuf_push(&term_sb, rst)
                    strbuf_push(&term_sb, "\n")
                idx = idx + 1
        else:
            strbuf_push(&term_sb, bold)
            strbuf_push(&term_sb, "--- ")
            strbuf_push(&term_sb, label_a)
            strbuf_push(&term_sb, "\n+++ ")
            strbuf_push(&term_sb, label_b)
            strbuf_push(&term_sb, rst)
            strbuf_push(&term_sb, "\n")

            strbuf_push(&html_sb, "<table class=\"diff-tbl\"><thead><tr><th>A</th><th>B</th><th></th><th>Content</th></tr></thead><tbody>")

            var ctx = opts.context_lines
            var keep: vector[int] = []
            k = 0
            while k < nops:
                keep.push(0)
                k = k + 1
            k = 0
            while k < nops:
                if ops[k] != 0:
                    var lo = k - ctx
                    if lo < 0:
                        lo = 0
                    var hi = k + ctx
                    if hi >= nops:
                        hi = nops - 1
                    var c = lo
                    while c <= hi:
                        keep[c] = 1
                        c = c + 1
                k = k + 1

            k = 0
            while k < nops:
                if keep[k] == 0:
                    k = k + 1
                else:
                    var h_start = k
                    var h_end = k
                    while h_end + 1 < nops and keep[h_end + 1] == 1:
                        h_end = h_end + 1

                    var a_start = 1
                    var b_start = 1
                    var a_cnt = 0
                    var b_cnt = 0
                    var found_a = 0
                    var found_b = 0
                    var p = h_start
                    while p <= h_end:
                        if op_a[p] >= 0:
                            if found_a == 0:
                                a_start = op_a[p] + 1
                                found_a = 1
                            a_cnt = a_cnt + 1
                        if op_b[p] >= 0:
                            if found_b == 0:
                                b_start = op_b[p] + 1
                                found_b = 1
                            b_cnt = b_cnt + 1
                        p = p + 1

                    strbuf_push(&term_sb, cyan)
                    strbuf_push(&term_sb, "@@ -")
                    strbuf_push_int(&term_sb, a_start)
                    strbuf_push(&term_sb, ",")
                    strbuf_push_int(&term_sb, a_cnt)
                    strbuf_push(&term_sb, " +")
                    strbuf_push_int(&term_sb, b_start)
                    strbuf_push(&term_sb, ",")
                    strbuf_push_int(&term_sb, b_cnt)
                    strbuf_push(&term_sb, " @@")
                    strbuf_push(&term_sb, rst)
                    strbuf_push(&term_sb, "\n")

                    strbuf_push(&html_sb, "<tr class=\"hunk\"><td colspan=\"4\">@@ -")
                    strbuf_push_int(&html_sb, a_start)
                    strbuf_push(&html_sb, ",")
                    strbuf_push_int(&html_sb, a_cnt)
                    strbuf_push(&html_sb, " +")
                    strbuf_push_int(&html_sb, b_start)
                    strbuf_push(&html_sb, ",")
                    strbuf_push_int(&html_sb, b_cnt)
                    strbuf_push(&html_sb, " @@</td></tr>")

                    p = h_start
                    while p <= h_end:
                        var op2 = ops[p]
                        if op2 == 0:
                            var line_s = lines_a[op_a[p]]
                            strbuf_push(&term_sb, dim)
                            strbuf_push(&term_sb, " ")
                            strbuf_push(&term_sb, line_s)
                            strbuf_push(&term_sb, rst)
                            strbuf_push(&term_sb, "\n")

                            strbuf_push(&html_sb, "<tr class=\"eq\"><td class=\"ln\">")
                            strbuf_push_int(&html_sb, op_a[p] + 1)
                            strbuf_push(&html_sb, "</td><td class=\"ln\">")
                            strbuf_push_int(&html_sb, op_b[p] + 1)
                            strbuf_push(&html_sb, "</td><td class=\"sig\"> </td><td class=\"code\">")
                            strbuf_push(&html_sb, d_html_escape(line_s))
                            strbuf_push(&html_sb, "</td></tr>")
                        elif op2 == 1 and opts.word_diff == 1 and p + 1 <= h_end and ops[p + 1] == 2:
                            var ic = _inline_char_diff(lines_a[op_a[p]], lines_b[op_b[p + 1]], opts.color)
                            var ta = ic[0]
                            var tb = ic[1]
                            var ha = ic[2]
                            var hb = ic[3]
                            strbuf_push(&term_sb, red)
                            strbuf_push(&term_sb, "-")
                            strbuf_push(&term_sb, rst)
                            strbuf_push(&term_sb, ta)
                            strbuf_push(&term_sb, "\n")
                            strbuf_push(&term_sb, grn)
                            strbuf_push(&term_sb, "+")
                            strbuf_push(&term_sb, rst)
                            strbuf_push(&term_sb, tb)
                            strbuf_push(&term_sb, "\n")

                            strbuf_push(&html_sb, "<tr class=\"del\"><td class=\"ln\">")
                            strbuf_push_int(&html_sb, op_a[p] + 1)
                            strbuf_push(&html_sb, "</td><td class=\"ln\"></td><td class=\"sig\">-</td><td class=\"code\">")
                            strbuf_push(&html_sb, ha)
                            strbuf_push(&html_sb, "</td></tr>")

                            strbuf_push(&html_sb, "<tr class=\"add\"><td class=\"ln\"></td><td class=\"ln\">")
                            strbuf_push_int(&html_sb, op_b[p + 1] + 1)
                            strbuf_push(&html_sb, "</td><td class=\"sig\">+</td><td class=\"code\">")
                            strbuf_push(&html_sb, hb)
                            strbuf_push(&html_sb, "</td></tr>")
                            p = p + 1
                        elif op2 == 1:
                            var line_d = lines_a[op_a[p]]
                            strbuf_push(&term_sb, red)
                            strbuf_push(&term_sb, "-")
                            strbuf_push(&term_sb, line_d)
                            strbuf_push(&term_sb, rst)
                            strbuf_push(&term_sb, "\n")

                            strbuf_push(&html_sb, "<tr class=\"del\"><td class=\"ln\">")
                            strbuf_push_int(&html_sb, op_a[p] + 1)
                            strbuf_push(&html_sb, "</td><td class=\"ln\"></td><td class=\"sig\">-</td><td class=\"code\">")
                            strbuf_push(&html_sb, d_html_escape(line_d))
                            strbuf_push(&html_sb, "</td></tr>")
                        else:
                            var line_i = lines_b[op_b[p]]
                            strbuf_push(&term_sb, grn)
                            strbuf_push(&term_sb, "+")
                            strbuf_push(&term_sb, line_i)
                            strbuf_push(&term_sb, rst)
                            strbuf_push(&term_sb, "\n")

                            strbuf_push(&html_sb, "<tr class=\"add\"><td class=\"ln\"></td><td class=\"ln\">")
                            strbuf_push_int(&html_sb, op_b[p] + 1)
                            strbuf_push(&html_sb, "</td><td class=\"sig\">+</td><td class=\"code\">")
                            strbuf_push(&html_sb, d_html_escape(line_i))
                            strbuf_push(&html_sb, "</td></tr>")
                        p = p + 1
                    k = h_end + 1
            strbuf_push(&html_sb, "</tbody></table>")

    var sum_sb = strbuf_new(128)
    strbuf_push(&sum_sb, "+")
    strbuf_push_int(&sum_sb, added)
    strbuf_push(&sum_sb, " -")
    strbuf_push_int(&sum_sb, removed)
    strbuf_push(&sum_sb, " lines")
    var summary = strbuf_finish(&sum_sb)
    strbuf_free(&sum_sb)

    var jsb = strbuf_new(256)
    strbuf_push(&jsb, "{\"mode\":\"text\",\"identical\":")
    if identical == 1:
        strbuf_push(&jsb, "true")
    else:
        strbuf_push(&jsb, "false")
    strbuf_push(&jsb, ",\"added\":")
    strbuf_push_int(&jsb, added)
    strbuf_push(&jsb, ",\"removed\":")
    strbuf_push_int(&jsb, removed)
    strbuf_push(&jsb, ",\"summary\":")
    strbuf_push(&jsb, d_json_escape(summary))
    strbuf_push(&jsb, "}")

    var res = DiffResult("text", identical, added, removed, 0, strbuf_finish(&term_sb), strbuf_finish(&html_sb), strbuf_finish(&jsb), summary)
    strbuf_free(&term_sb)
    strbuf_free(&html_sb)
    strbuf_free(&jsb)
    return res

fn diff_text_files(path_a: string, path_b: string, opts: DiffOpts) -> DiffResult:
    var src_a = read_text(path_a)
    var src_b = read_text(path_b)
    return diff_text_strings(path_a, path_b, src_a, src_b, opts)
