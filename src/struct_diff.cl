import std.strbuf
import std.fs
import std.json
import std.yaml
import diff_util

fn _json_kind_name(k: int) -> string:
    if k == 0:
        return "null"
    if k == 1:
        return "bool"
    if k == 2:
        return "int"
    if k == 3:
        return "float"
    if k == 4:
        return "string"
    if k == 5:
        return "array"
    if k == 6:
        return "object"
    return "unknown"

fn _json_collect_keys(&doc: JsonDoc, obj_node: int) -> vector[string]:
    var keys: vector[string] = []
    var i = 0
    var n = doc.edge_parent.len()
    while i < n:
        if doc.edge_parent[i] == obj_node:
            keys.push(doc.edge_key[i])
        i = i + 1
    return keys

fn _json_walk(&da: JsonDoc, na: int, &db: JsonDoc, nb: int, path: string, &opts: DiffOpts, &term_sb: StrBuf, &html_sb: StrBuf, &counts: vector[int]):
    // counts[0] = added, counts[1] = removed, counts[2] = modified
    var red = d_ansi(opts.color, "31")
    var grn = d_ansi(opts.color, "32")
    var ylw = d_ansi(opts.color, "33")
    var rst = d_ansi(opts.color, "0")

    var ka = da.kind(na)
    var kb = db.kind(nb)
    if ka != kb:
        counts[2] = counts[2] + 1
        var va = da.to_json(na)
        var vb = db.to_json(nb)
        strbuf_push(&term_sb, ylw)
        strbuf_push(&term_sb, "~ [TYPE] ")
        strbuf_push(&term_sb, path)
        strbuf_push(&term_sb, ": ")
        strbuf_push(&term_sb, _json_kind_name(ka))
        strbuf_push(&term_sb, " -> ")
        strbuf_push(&term_sb, _json_kind_name(kb))
        strbuf_push(&term_sb, " (")
        strbuf_push(&term_sb, rst)
        strbuf_push(&term_sb, red)
        strbuf_push(&term_sb, va)
        strbuf_push(&term_sb, rst)
        strbuf_push(&term_sb, " -> ")
        strbuf_push(&term_sb, grn)
        strbuf_push(&term_sb, vb)
        strbuf_push(&term_sb, rst)
        strbuf_push(&term_sb, ")\n")

        strbuf_push(&html_sb, "<tr class=\"mod\"><td>TYPE</td><td>")
        strbuf_push(&html_sb, d_html_escape(path))
        strbuf_push(&html_sb, "</td><td>")
        strbuf_push(&html_sb, d_html_escape(va))
        strbuf_push(&html_sb, "</td><td>")
        strbuf_push(&html_sb, d_html_escape(vb))
        strbuf_push(&html_sb, "</td></tr>")
        return

    if ka == 6:
        // JSON_OBJECT: key-order independent
        var keys_a = _json_collect_keys(&da, na)
        var keys_b = _json_collect_keys(&db, nb)
        var i = 0
        while i < keys_a.len():
            var k = keys_a[i]
            if d_vec_contains(&opts.ignore_keys, k) == 0:
                var child_path = path + "." + k
                var ca = da.jget(na, k)
                var cb = db.jget(nb, k)
                if cb < 0:
                    counts[1] = counts[1] + 1
                    var va2 = da.to_json(ca)
                    strbuf_push(&term_sb, red)
                    strbuf_push(&term_sb, "- [REMOVED] ")
                    strbuf_push(&term_sb, child_path)
                    strbuf_push(&term_sb, " = ")
                    strbuf_push(&term_sb, va2)
                    strbuf_push(&term_sb, rst)
                    strbuf_push(&term_sb, "\n")

                    strbuf_push(&html_sb, "<tr class=\"del\"><td>REMOVED</td><td>")
                    strbuf_push(&html_sb, d_html_escape(child_path))
                    strbuf_push(&html_sb, "</td><td>")
                    strbuf_push(&html_sb, d_html_escape(va2))
                    strbuf_push(&html_sb, "</td><td></td></tr>")
                else:
                    _json_walk(&da, ca, &db, cb, child_path, &opts, &term_sb, &html_sb, &counts)
            i = i + 1

        var j = 0
        while j < keys_b.len():
            var k2 = keys_b[j]
            if d_vec_contains(&opts.ignore_keys, k2) == 0:
                var ca2 = da.jget(na, k2)
                if ca2 < 0:
                    counts[0] = counts[0] + 1
                    var child_path2 = path + "." + k2
                    var cb2 = db.jget(nb, k2)
                    var vb2 = db.to_json(cb2)
                    strbuf_push(&term_sb, grn)
                    strbuf_push(&term_sb, "+ [ADDED]   ")
                    strbuf_push(&term_sb, child_path2)
                    strbuf_push(&term_sb, " = ")
                    strbuf_push(&term_sb, vb2)
                    strbuf_push(&term_sb, rst)
                    strbuf_push(&term_sb, "\n")

                    strbuf_push(&html_sb, "<tr class=\"add\"><td>ADDED</td><td>")
                    strbuf_push(&html_sb, d_html_escape(child_path2))
                    strbuf_push(&html_sb, "</td><td></td><td>")
                    strbuf_push(&html_sb, d_html_escape(vb2))
                    strbuf_push(&html_sb, "</td></tr>")
            j = j + 1
        return

    if ka == 5:
        // JSON_ARRAY
        var la = da.arr_len(na)
        var lb = db.arr_len(nb)
        var min_l = la
        if lb < min_l:
            min_l = lb
        var idx = 0
        while idx < min_l:
            var elem_path = path + "[" + str(idx) + "]"
            _json_walk(&da, da.at(na, idx), &db, db.at(nb, idx), elem_path, &opts, &term_sb, &html_sb, &counts)
            idx = idx + 1
        while idx < la:
            counts[1] = counts[1] + 1
            var ep = path + "[" + str(idx) + "]"
            var va3 = da.to_json(da.at(na, idx))
            strbuf_push(&term_sb, red)
            strbuf_push(&term_sb, "- [REMOVED] ")
            strbuf_push(&term_sb, ep)
            strbuf_push(&term_sb, " = ")
            strbuf_push(&term_sb, va3)
            strbuf_push(&term_sb, rst)
            strbuf_push(&term_sb, "\n")

            strbuf_push(&html_sb, "<tr class=\"del\"><td>REMOVED</td><td>")
            strbuf_push(&html_sb, d_html_escape(ep))
            strbuf_push(&html_sb, "</td><td>")
            strbuf_push(&html_sb, d_html_escape(va3))
            strbuf_push(&html_sb, "</td><td></td></tr>")
            idx = idx + 1
        while idx < lb:
            counts[0] = counts[0] + 1
            var ep2 = path + "[" + str(idx) + "]"
            var vb3 = db.to_json(db.at(nb, idx))
            strbuf_push(&term_sb, grn)
            strbuf_push(&term_sb, "+ [ADDED]   ")
            strbuf_push(&term_sb, ep2)
            strbuf_push(&term_sb, " = ")
            strbuf_push(&term_sb, vb3)
            strbuf_push(&term_sb, rst)
            strbuf_push(&term_sb, "\n")

            strbuf_push(&html_sb, "<tr class=\"add\"><td>ADDED</td><td>")
            strbuf_push(&html_sb, d_html_escape(ep2))
            strbuf_push(&html_sb, "</td><td></td><td>")
            strbuf_push(&html_sb, d_html_escape(vb3))
            strbuf_push(&html_sb, "</td></tr>")
            idx = idx + 1
        return

    // Scalar value comparison
    var sa = da.as_str(na)
    var sb = db.as_str(nb)
    if sa != sb:
        counts[2] = counts[2] + 1
        var va4 = da.to_json(na)
        var vb4 = db.to_json(nb)
        strbuf_push(&term_sb, ylw)
        strbuf_push(&term_sb, "~ [CHANGED] ")
        strbuf_push(&term_sb, path)
        strbuf_push(&term_sb, ": ")
        strbuf_push(&term_sb, rst)
        strbuf_push(&term_sb, red)
        strbuf_push(&term_sb, va4)
        strbuf_push(&term_sb, rst)
        strbuf_push(&term_sb, " -> ")
        strbuf_push(&term_sb, grn)
        strbuf_push(&term_sb, vb4)
        strbuf_push(&term_sb, rst)
        strbuf_push(&term_sb, "\n")

        strbuf_push(&html_sb, "<tr class=\"mod\"><td>CHANGED</td><td>")
        strbuf_push(&html_sb, d_html_escape(path))
        strbuf_push(&html_sb, "</td><td>")
        strbuf_push(&html_sb, d_html_escape(va4))
        strbuf_push(&html_sb, "</td><td>")
        strbuf_push(&html_sb, d_html_escape(vb4))
        strbuf_push(&html_sb, "</td></tr>")

fn diff_json_files(path_a: string, path_b: string, opts: DiffOpts) -> DiffResult:
    var src_a = read_text(path_a)
    var src_b = read_text(path_b)
    var da = json_parse(src_a)
    var db = json_parse(src_b)

    var term_sb = strbuf_new(1024)
    var html_sb = strbuf_new(1024)
    var bold = d_ansi(opts.color, "1")
    var rst = d_ansi(opts.color, "0")

    strbuf_push(&term_sb, bold)
    strbuf_push(&term_sb, "JSON Structural Diff: ")
    strbuf_push(&term_sb, path_a)
    strbuf_push(&term_sb, " vs ")
    strbuf_push(&term_sb, path_b)
    strbuf_push(&term_sb, rst)
    strbuf_push(&term_sb, "\n")

    strbuf_push(&html_sb, "<table class=\"diff-tbl\"><thead><tr><th>Change</th><th>Path</th><th>Old</th><th>New</th></tr></thead><tbody>")

    var counts: vector[int] = [0, 0, 0]
    if da.ok == 1 and db.ok == 1:
        _json_walk(&da, da.root, &db, db.root, "$", &opts, &term_sb, &html_sb, &counts)
    else:
        counts[2] = 1
        strbuf_push(&term_sb, "JSON parse error: ")
        if da.ok == 0:
            strbuf_push(&term_sb, path_a + ": " + da.err + " ")
        if db.ok == 0:
            strbuf_push(&term_sb, path_b + ": " + db.err)
        strbuf_push(&term_sb, "\n")

    strbuf_push(&html_sb, "</tbody></table>")

    var added = counts[0]
    var removed = counts[1]
    var modified = counts[2]
    var identical = 0
    if added == 0 and removed == 0 and modified == 0:
        identical = 1
        strbuf_clear(&term_sb)

    var sum_sb = strbuf_new(96)
    strbuf_push(&sum_sb, "+")
    strbuf_push_int(&sum_sb, added)
    strbuf_push(&sum_sb, " -")
    strbuf_push_int(&sum_sb, removed)
    strbuf_push(&sum_sb, " ~")
    strbuf_push_int(&sum_sb, modified)
    strbuf_push(&sum_sb, " JSON paths")
    var summary = strbuf_finish(&sum_sb)
    strbuf_free(&sum_sb)

    var jsb = strbuf_new(256)
    strbuf_push(&jsb, "{\"mode\":\"json\",\"identical\":")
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

    var res = DiffResult("json", identical, added, removed, modified, strbuf_finish(&term_sb), strbuf_finish(&html_sb), strbuf_finish(&jsb), summary)
    strbuf_free(&term_sb)
    strbuf_free(&html_sb)
    strbuf_free(&jsb)
    return res

fn diff_yaml_files(path_a: string, path_b: string, opts: DiffOpts) -> DiffResult:
    var src_a = read_text(path_a)
    var src_b = read_text(path_b)
    var da = yaml_parse(src_a)
    var db = yaml_parse(src_b)

    var term_sb = strbuf_new(1024)
    var html_sb = strbuf_new(1024)
    var red = d_ansi(opts.color, "31")
    var grn = d_ansi(opts.color, "32")
    var ylw = d_ansi(opts.color, "33")
    var bold = d_ansi(opts.color, "1")
    var rst = d_ansi(opts.color, "0")

    strbuf_push(&term_sb, bold)
    strbuf_push(&term_sb, "YAML Structural Diff: ")
    strbuf_push(&term_sb, path_a)
    strbuf_push(&term_sb, " vs ")
    strbuf_push(&term_sb, path_b)
    strbuf_push(&term_sb, rst)
    strbuf_push(&term_sb, "\n")

    strbuf_push(&html_sb, "<table class=\"diff-tbl\"><thead><tr><th>Change</th><th>Key</th><th>Old</th><th>New</th></tr></thead><tbody>")

    var added = 0
    var removed = 0
    var modified = 0

    for k in da.kv:
        if d_vec_contains(&opts.ignore_keys, k) == 0:
            var va = da.kv[k]
            if yaml_has(db, k) == 0:
                removed = removed + 1
                strbuf_push(&term_sb, red)
                strbuf_push(&term_sb, "- [REMOVED] ")
                strbuf_push(&term_sb, k)
                strbuf_push(&term_sb, ": ")
                strbuf_push(&term_sb, va)
                strbuf_push(&term_sb, rst)
                strbuf_push(&term_sb, "\n")
                strbuf_push(&html_sb, "<tr class=\"del\"><td>REMOVED</td><td>")
                strbuf_push(&html_sb, d_html_escape(k))
                strbuf_push(&html_sb, "</td><td>")
                strbuf_push(&html_sb, d_html_escape(va))
                strbuf_push(&html_sb, "</td><td></td></tr>")
            else:
                var vb = db.kv[k]
                if va != vb:
                    modified = modified + 1
                    strbuf_push(&term_sb, ylw)
                    strbuf_push(&term_sb, "~ [CHANGED] ")
                    strbuf_push(&term_sb, k)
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
                    strbuf_push(&html_sb, "<tr class=\"mod\"><td>CHANGED</td><td>")
                    strbuf_push(&html_sb, d_html_escape(k))
                    strbuf_push(&html_sb, "</td><td>")
                    strbuf_push(&html_sb, d_html_escape(va))
                    strbuf_push(&html_sb, "</td><td>")
                    strbuf_push(&html_sb, d_html_escape(vb))
                    strbuf_push(&html_sb, "</td></tr>")

    for k2 in db.kv:
        if d_vec_contains(&opts.ignore_keys, k2) == 0:
            if yaml_has(da, k2) == 0:
                added = added + 1
                var vb2 = db.kv[k2]
                strbuf_push(&term_sb, grn)
                strbuf_push(&term_sb, "+ [ADDED]   ")
                strbuf_push(&term_sb, k2)
                strbuf_push(&term_sb, ": ")
                strbuf_push(&term_sb, vb2)
                strbuf_push(&term_sb, rst)
                strbuf_push(&term_sb, "\n")
                strbuf_push(&html_sb, "<tr class=\"add\"><td>ADDED</td><td>")
                strbuf_push(&html_sb, d_html_escape(k2))
                strbuf_push(&html_sb, "</td><td></td><td>")
                strbuf_push(&html_sb, d_html_escape(vb2))
                strbuf_push(&html_sb, "</td></tr>")

    // Compare lists
    for lk in da.lists:
        if d_vec_contains(&opts.ignore_keys, lk) == 0:
            var la = da.lists[lk]
            var lb = yaml_get_list(db, lk)
            if la.len() != lb.len():
                modified = modified + 1
                strbuf_push(&term_sb, ylw)
                strbuf_push(&term_sb, "~ [LIST]    ")
                strbuf_push(&term_sb, lk)
                strbuf_push(&term_sb, " len: ")
                strbuf_push_int(&term_sb, la.len())
                strbuf_push(&term_sb, " -> ")
                strbuf_push_int(&term_sb, lb.len())
                strbuf_push(&term_sb, rst)
                strbuf_push(&term_sb, "\n")
            else:
                var li = 0
                while li < la.len():
                    if la[li] != lb[li]:
                        modified = modified + 1
                        strbuf_push(&term_sb, ylw)
                        strbuf_push(&term_sb, "~ [LIST]    ")
                        strbuf_push(&term_sb, lk)
                        strbuf_push(&term_sb, "[")
                        strbuf_push_int(&term_sb, li)
                        strbuf_push(&term_sb, "]: ")
                        strbuf_push(&term_sb, la[li])
                        strbuf_push(&term_sb, " -> ")
                        strbuf_push(&term_sb, lb[li])
                        strbuf_push(&term_sb, rst)
                        strbuf_push(&term_sb, "\n")
                    li = li + 1

    strbuf_push(&html_sb, "</tbody></table>")

    var identical = 0
    if added == 0 and removed == 0 and modified == 0:
        identical = 1
        strbuf_clear(&term_sb)

    var sum_sb = strbuf_new(96)
    strbuf_push(&sum_sb, "+")
    strbuf_push_int(&sum_sb, added)
    strbuf_push(&sum_sb, " -")
    strbuf_push_int(&sum_sb, removed)
    strbuf_push(&sum_sb, " ~")
    strbuf_push_int(&sum_sb, modified)
    strbuf_push(&sum_sb, " YAML keys")
    var summary = strbuf_finish(&sum_sb)
    strbuf_free(&sum_sb)

    var jsb = strbuf_new(256)
    strbuf_push(&jsb, "{\"mode\":\"yaml\",\"identical\":")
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

    var res = DiffResult("yaml", identical, added, removed, modified, strbuf_finish(&term_sb), strbuf_finish(&html_sb), strbuf_finish(&jsb), summary)
    strbuf_free(&term_sb)
    strbuf_free(&html_sb)
    strbuf_free(&jsb)
    return res
