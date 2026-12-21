import diff_util
import text_diff
import struct_diff
import csv_diff
import img_diff
import pdf_diff
import html_report
import std.fs
import std.strbuf

fn _print_version():
    println("cluster-diff v1.0.0 (Pure Cluster Semantic Diff)")

fn _print_help():
    println("cluster-diff v1.0.0 - Smart Semantic Diff for Code, JSON, YAML, CSV, Images & PDFs")
    println("")
    println("Usage:")
    println("  cluster-diff [options] <fileA|dirA> <fileB|dirB>")
    println("")
    println("Options:")
    println("  -m, --mode <auto|text|json|yaml|csv|image|pdf>")
    println("                         Diff engine mode (default: auto by extension)")
    println("  -U, --context <N>      Context lines for unified text diff (default: 3)")
    println("  -y, --side-by-side     Side-by-side terminal view for text/code")
    println("  -w, --ignore-ws        Ignore whitespace differences")
    println("  -B, --ignore-blank     Ignore blank lines")
    println("  -i, --ignore-case      Case-insensitive text diff")
    println("      --no-word-diff     Disable inline character highlight on changed lines")
    println("      --key <col>        Primary key column for CSV/TSV row matching")
    println("      --ignore-key <k>   Ignore a key/column (JSON/YAML/CSV; repeatable)")
    println("      --threshold <N>    Per-channel pixel tolerance 0..255 for images (default: 0)")
    println("      --out-img <file>   Write visual PNG diff highlight image")
    println("      --html <file>      Write standalone HTML diff report")
    println("      --json             Output machine-readable JSON summary")
    println("      --stat             Show summary stats only")
    println("      --color <auto|always|never>")
    println("                         ANSI color output (default: always)")
    println("  -q, --quiet            No output; exit code only (0=same, 1=diff, 2=err)")
    println("  -v, --version          Print version")
    println("  -h, --help             Show this help")

fn _diff_pair(pa: string, pb: string, opts: DiffOpts) -> DiffResult:
    var mode = d_detect_mode(pa, pb, opts.mode)
    if mode == "json":
        return diff_json_files(pa, pb, opts)
    if mode == "yaml":
        return diff_yaml_files(pa, pb, opts)
    if mode == "csv":
        return diff_csv_files(pa, pb, opts)
    if mode == "image":
        return diff_image_files(pa, pb, opts)
    if mode == "pdf":
        return diff_pdf_files(pa, pb, opts)
    return diff_text_files(pa, pb, opts)

fn _diff_dirs(da: string, db: string, opts: DiffOpts) -> int:
    var files_a = list_dir(da)
    var files_b = list_dir(db)
    var red = d_ansi(opts.color, "31")
    var grn = d_ansi(opts.color, "32")
    var bold = d_ansi(opts.color, "1")
    var rst = d_ansi(opts.color, "0")

    var any_diff = 0
    var i = 0
    while i < files_a.len():
        var name = files_a[i]
        if name != "." and name != "..":
            var pa = da + "/" + name
            var pb = db + "/" + name
            if d_vec_contains(&files_b, name) == 0:
                any_diff = 1
                if opts.quiet == 0:
                    println(red + "Only in " + da + ": " + name + rst)
            else:
                if dir_exists(pa) == 1 and dir_exists(pb) == 1:
                    var sub_rc = _diff_dirs(pa, pb, opts)
                    if sub_rc != 0:
                        any_diff = 1
                else:
                    var r = _diff_pair(pa, pb, opts)
                    if r.identical == 0:
                        any_diff = 1
                        if opts.quiet == 0:
                            if opts.stat_only == 1:
                                println(bold + pa + " vs " + pb + rst + ": " + r.summary)
                            elif opts.json_out == 1:
                                println(r.json_out)
                            else:
                                print(r.terminal_out)
        i = i + 1

    var j = 0
    while j < files_b.len():
        var name2 = files_b[j]
        if name2 != "." and name2 != "..":
            if d_vec_contains(&files_a, name2) == 0:
                any_diff = 1
                if opts.quiet == 0:
                    println(grn + "Only in " + db + ": " + name2 + rst)
        j = j + 1

    return any_diff

fn main() -> int:
    var argc = sys_argc()
    var opts = d_default_opts()
    var pos_args: vector[string] = []

    var i = 0
    while i < argc:
        var a = sys_arg(i)
        if a == "-h" or a == "--help":
            _print_help()
            return 0
        elif a == "-v" or a == "--version":
            _print_version()
            return 0
        elif a == "-y" or a == "--side-by-side":
            opts.side_by_side = 1
        elif a == "-w" or a == "--ignore-ws":
            opts.ignore_ws = 1
        elif a == "-B" or a == "--ignore-blank":
            opts.ignore_blank = 1
        elif a == "-i" or a == "--ignore-case":
            opts.ignore_case = 1
        elif a == "--no-word-diff":
            opts.word_diff = 0
        elif a == "--json":
            opts.json_out = 1
        elif a == "--stat":
            opts.stat_only = 1
        elif a == "-q" or a == "--quiet":
            opts.quiet = 1
        elif (a == "-m" or a == "--mode") and i + 1 < argc:
            i = i + 1
            opts.mode = sys_arg(i)
        elif (a == "-U" or a == "--context") and i + 1 < argc:
            i = i + 1
            opts.context_lines = to_int(sys_arg(i))
        elif a == "--key" and i + 1 < argc:
            i = i + 1
            opts.key_col = sys_arg(i)
        elif a == "--ignore-key" and i + 1 < argc:
            i = i + 1
            opts.ignore_keys.push(sys_arg(i))
        elif a == "--threshold" and i + 1 < argc:
            i = i + 1
            opts.threshold = to_int(sys_arg(i))
        elif a == "--out-img" and i + 1 < argc:
            i = i + 1
            opts.out_img_path = sys_arg(i)
        elif a == "--html" and i + 1 < argc:
            i = i + 1
            opts.html_path = sys_arg(i)
        elif a == "--color" and i + 1 < argc:
            i = i + 1
            if sys_arg(i) == "never":
                opts.color = 0
            else:
                opts.color = 1
        else:
            pos_args.push(a)
        i = i + 1

    if pos_args.len() == 0:
        println("cluster-diff v1.0.0 - Interactive Mode")
        var in_a = d_trim(input("Path A: "))
        var in_b = d_trim(input("Path B: "))
        if len(in_a) == 0 or len(in_b) == 0:
            _print_help()
            return 2
        pos_args.push(in_a)
        pos_args.push(in_b)

    if pos_args.len() < 2:
        println("Error: Please provide two paths to compare. Run --help for usage.")
        return 2

    var path_a = pos_args[0]
    var path_b = pos_args[1]

    if path_exists(path_a) == 0:
        if opts.quiet == 0:
            println("Error: Path not found: " + path_a)
        return 2
    if path_exists(path_b) == 0:
        if opts.quiet == 0:
            println("Error: Path not found: " + path_b)
        return 2

    if dir_exists(path_a) == 1 and dir_exists(path_b) == 1:
        var drc = _diff_dirs(path_a, path_b, opts)
        return drc

    var res = _diff_pair(path_a, path_b, opts)

    if len(opts.html_path) > 0:
        write_html_report(opts.html_path, path_a, path_b, &res)

    if opts.quiet == 0:
        if opts.json_out == 1:
            println(res.json_out)
        elif opts.stat_only == 1:
            println(res.summary)
        elif res.identical == 0:
            print(res.terminal_out)

    if res.identical == 1:
        return 0
    return 1
