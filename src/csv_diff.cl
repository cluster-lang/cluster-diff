import std.strbuf
import std.fs
import std.csv
import diff_util

fn _csv_find_col(&headers: vector[string], name: string) -> int:
    var i = 0
    while i < headers.len():
        if headers[i] == name:
            return i
        i = i + 1
    return -1

fn _csv_row_summary(&headers: vector[string], &row: vector[string]) -> string:
    var sb = strbuf_new(128)
    strbuf_push(&sb, "{")
    var i = 0
    var n = row.len()
    while i < n:
        if i > 0:
            strbuf_push(&sb, ", ")
        if i < headers.len():
            strbuf_push(&sb, headers[i])
        else:
            strbuf_push(&sb, "col")
            strbuf_push_int(&sb, i)
        strbuf_push(&sb, ": ")
        strbuf_push(&sb, row[i])
        i = i + 1
    strbuf_push(&sb, "}")
    var out = strbuf_finish(&sb)
    strbuf_free(&sb)
    return out

fn diff_csv_files(path_a: string, path_b: string, opts: DiffOpts) -> DiffResult:
    var delim = 44
    if d_ends_with(d_to_lower(path_a), ".tsv") == 1 or d_ends_with(d_to_lower(path_b), ".tsv") == 1:
        delim = 9

    var src_a = read_text(path_a)
    var src_b = read_text(path_b)
    var rows_a = csv_parse(src_a, delim)
    var rows_b = csv_parse(src_b, delim)

    var hdr_a: vector[string] = []
    var hdr_b: vector[string] = []
    if rows_a.len() > 0:
        hdr_a = rows_a[0]
    if rows_b.len() > 0:
        hdr_b = rows_b[0]

    var added = 0
    var removed = 0
    var modified = 0

    var term_sb = strbuf_new(2048)
    var html_sb = strbuf_new(2048)
    var red = d_ansi(opts.color, "31")
    var grn = d_ansi(opts.color, "32")
    var ylw = d_ansi(opts.color, "33")
    var bold = d_ansi(opts.color, "1")
    var rst = d_ansi(opts.color, "0")

    strbuf_push(&term_sb, bold)
    strbuf_push(&term_sb, "CSV Diff: ")
    strbuf_push(&term_sb, path_a)
    strbuf_push(&term_sb, " vs ")
    strbuf_push(&term_sb, path_b)
    strbuf_push(&term_sb, rst)
    strbuf_push(&term_sb, "\n")

    strbuf_push(&html_sb, "<table class=\"diff-tbl\"><thead><tr><th>Status</th><th>Row / Key</th><th>Column</th><th>Old</th><th>New</th></tr></thead><tbody>")

    var key_idx_a = -1
    var key_idx_b = -1
    if len(opts.key_col) > 0:
        key_idx_a = _csv_find_col(&hdr_a, opts.key_col)
        key_idx_b = _csv_find_col(&hdr_b, opts.key_col)

    if key_idx_a >= 0 and key_idx_b >= 0:
        // Keyed row matching!
        var seen_b: vector[int] = []
        var j = 0
        while j < rows_b.len():
            seen_b.push(0)
            j = j + 1

        var i = 1
        while i < rows_a.len():
            var ra = rows_a[i]
            var kval = ""
            if key_idx_a < ra.len():
                kval = ra[key_idx_a]
            var match_j = -1
            j = 1
            while j < rows_b.len():
                if seen_b[j] == 0:
                    var rb_cand = rows_b[j]
                    if key_idx_b < rb_cand.len() and rb_cand[key_idx_b] == kval:
                        match_j = j
                        seen_b[j] = 1
                        j = rows_b.len()
                j = j + 1
            if match_j < 0:
                removed = removed + 1
                var rs = _csv_row_summary(&hdr_a, &ra)
                strbuf_push(&term_sb, red)
                strbuf_push(&term_sb, "- [REMOVED] key=")
                strbuf_push(&term_sb, kval)
                strbuf_push(&term_sb, " ")
                strbuf_push(&term_sb, rs)
                strbuf_push(&term_sb, rst)
                strbuf_push(&term_sb, "\n")

                strbuf_push(&html_sb, "<tr class=\"del\"><td>REMOVED</td><td>")
                strbuf_push(&html_sb, d_html_escape(kval))
                strbuf_push(&html_sb, "</td><td>*</td><td>")
                strbuf_push(&html_sb, d_html_escape(rs))
                strbuf_push(&html_sb, "</td><td></td></tr>")
            else:
                var rb = rows_b[match_j]
                var c = 0
                while c < hdr_a.len():
                    var col_name = hdr_a[c]
                    if d_vec_contains(&opts.ignore_keys, col_name) == 0:
                        var cb = _csv_find_col(&hdr_b, col_name)
                        var va = ""
                        if c < ra.len():
                            va = ra[c]
                        var vb = ""
                        if cb >= 0 and cb < rb.len():
                            vb = rb[cb]
                        if va != vb:
                            modified = modified + 1
                            strbuf_push(&term_sb, ylw)
                            strbuf_push(&term_sb, "~ [MODIFIED] key=")
                            strbuf_push(&term_sb, kval)
                            strbuf_push(&term_sb, " .")
                            strbuf_push(&term_sb, col_name)
                            strbuf_push(&term_sb, ": ")
                            strbuf_push(&term_sb, rst)
                            strbuf_push(&term_sb, red)
                            strbuf_push(&term_sb, va)
                            strbuf_push(&term_sb, rst)
                            strbuf_push(&term_sb, " -> ")
                            strbuf_push(&term_sb, grn)
                            strbuf_push(&term_sb, vb)
                            strbuf_push(&term_sb, rst)
                            strbuf_push(&term_sb, "\n")

                            strbuf_push(&html_sb, "<tr class=\"mod\"><td>MODIFIED</td><td>")
                            strbuf_push(&html_sb, d_html_escape(kval))
                            strbuf_push(&html_sb, "</td><td>")
                            strbuf_push(&html_sb, d_html_escape(col_name))
                            strbuf_push(&html_sb, "</td><td>")
                            strbuf_push(&html_sb, d_html_escape(va))
                            strbuf_push(&html_sb, "</td><td>")
                            strbuf_push(&html_sb, d_html_escape(vb))
                            strbuf_push(&html_sb, "</td></tr>")
                    c = c + 1
            i = i + 1

        j = 1
        while j < rows_b.len():
            if seen_b[j] == 0:
                var rb2 = rows_b[j]
                var kval2 = ""
                if key_idx_b < rb2.len():
                    kval2 = rb2[key_idx_b]
                added = added + 1
                var rs2 = _csv_row_summary(&hdr_b, &rb2)
                strbuf_push(&term_sb, grn)
                strbuf_push(&term_sb, "+ [ADDED]   key=")
                strbuf_push(&term_sb, kval2)
                strbuf_push(&term_sb, " ")
                strbuf_push(&term_sb, rs2)
                strbuf_push(&term_sb, rst)
                strbuf_push(&term_sb, "\n")

                strbuf_push(&html_sb, "<tr class=\"add\"><td>ADDED</td><td>")
                strbuf_push(&html_sb, d_html_escape(kval2))
                strbuf_push(&html_sb, "</td><td>*</td><td></td><td>")
                strbuf_push(&html_sb, d_html_escape(rs2))
                strbuf_push(&html_sb, "</td></tr>")
            j = j + 1
    else:
        // Positional row-by-row + cell comparison
        var na = rows_a.len()
        var nb = rows_b.len()
        var min_r = na
        if nb < min_r:
            min_r = nb
        var r = 0
        while r < min_r:
            var ra = rows_a[r]
            var rb = rows_b[r]
            var max_c = ra.len()
            if rb.len() > max_c:
                max_c = rb.len()
            var c = 0
            while c < max_c:
                var col_name = ""
                if c < hdr_a.len():
                    col_name = hdr_a[c]
                elif c < hdr_b.len():
                    col_name = hdr_b[c]
                else:
                    col_name = "col"
                if d_vec_contains(&opts.ignore_keys, col_name) == 0:
                    var va = ""
                    if c < ra.len():
                        va = ra[c]
                    var vb = ""
                    if c < rb.len():
                        vb = rb[c]
                    if va != vb:
                        modified = modified + 1
                        strbuf_push(&term_sb, ylw)
                        strbuf_push(&term_sb, "~ row ")
                        strbuf_push_int(&term_sb, r + 1)
                        strbuf_push(&term_sb, " [")
                        strbuf_push(&term_sb, col_name)
                        strbuf_push(&term_sb, "]: ")
                        strbuf_push(&term_sb, rst)
                        strbuf_push(&term_sb, red)
                        strbuf_push(&term_sb, va)
                        strbuf_push(&term_sb, rst)
                        strbuf_push(&term_sb, " -> ")
                        strbuf_push(&term_sb, grn)
                        strbuf_push(&term_sb, vb)
                        strbuf_push(&term_sb, rst)
                        strbuf_push(&term_sb, "\n")

                        strbuf_push(&html_sb, "<tr class=\"mod\"><td>MODIFIED</td><td>row ")
                        strbuf_push_int(&html_sb, r + 1)
                        strbuf_push(&html_sb, "</td><td>")
                        strbuf_push(&html_sb, d_html_escape(col_name))
                        strbuf_push(&html_sb, "</td><td>")
                        strbuf_push(&html_sb, d_html_escape(va))
                        strbuf_push(&html_sb, "</td><td>")
                        strbuf_push(&html_sb, d_html_escape(vb))
                        strbuf_push(&html_sb, "</td></tr>")
                c = c + 1
            r = r + 1
        while r < na:
            removed = removed + 1
            var rs3 = _csv_row_summary(&hdr_a, &rows_a[r])
            strbuf_push(&term_sb, red)
            strbuf_push(&term_sb, "- row ")
            strbuf_push_int(&term_sb, r + 1)
            strbuf_push(&term_sb, ": ")
            strbuf_push(&term_sb, rs3)
            strbuf_push(&term_sb, rst)
            strbuf_push(&term_sb, "\n")
            strbuf_push(&html_sb, "<tr class=\"del\"><td>REMOVED</td><td>row ")
            strbuf_push_int(&html_sb, r + 1)
            strbuf_push(&html_sb, "</td><td>*</td><td>")
            strbuf_push(&html_sb, d_html_escape(rs3))
            strbuf_push(&html_sb, "</td><td></td></tr>")
            r = r + 1
        while r < nb:
            added = added + 1
            var rs4 = _csv_row_summary(&hdr_b, &rows_b[r])
            strbuf_push(&term_sb, grn)
            strbuf_push(&term_sb, "+ row ")
            strbuf_push_int(&term_sb, r + 1)
            strbuf_push(&term_sb, ": ")
            strbuf_push(&term_sb, rs4)
            strbuf_push(&term_sb, rst)
            strbuf_push(&term_sb, "\n")
            strbuf_push(&html_sb, "<tr class=\"add\"><td>ADDED</td><td>row ")
            strbuf_push_int(&html_sb, r + 1)
            strbuf_push(&html_sb, "</td><td>*</td><td></td><td>")
            strbuf_push(&html_sb, d_html_escape(rs4))
            strbuf_push(&html_sb, "</td></tr>")
            r = r + 1

    strbuf_push(&html_sb, "</tbody></table>")

    var identical = 0
    if added == 0 and removed == 0 and modified == 0:
        identical = 1
        strbuf_clear(&term_sb)

    var sum_sb = strbuf_new(128)
    strbuf_push(&sum_sb, "+")
    strbuf_push_int(&sum_sb, added)
    strbuf_push(&sum_sb, " -")
    strbuf_push_int(&sum_sb, removed)
    strbuf_push(&sum_sb, " ~")
    strbuf_push_int(&sum_sb, modified)
    strbuf_push(&sum_sb, " CSV changes")
    var summary = strbuf_finish(&sum_sb)
    strbuf_free(&sum_sb)

    var jsb = strbuf_new(256)
    strbuf_push(&jsb, "{\"mode\":\"csv\",\"identical\":")
    if identical == 1:
        strbuf_push(&jsb, "true")
    else:
        strbuf_push(&jsb, "false")
    strbuf_push(&jsb, ",\"added\":")
    strbuf_push_int(&jsb, added)
    strbuf_push(&jsb, ",\"removed\":")
    strbuf_push_int(&jsb, removed)
    strbuf_push(&jsb, ",\"modified\":")
    strbuf_push_int(&jsb, modified)
    strbuf_push(&jsb, ",\"summary\":")
    strbuf_push(&jsb, d_json_escape(summary))
    strbuf_push(&jsb, "}")

    var res = DiffResult("csv", identical, added, removed, modified, strbuf_finish(&term_sb), strbuf_finish(&html_sb), strbuf_finish(&jsb), summary)
    strbuf_free(&term_sb)
    strbuf_free(&html_sb)
    strbuf_free(&jsb)
    return res
