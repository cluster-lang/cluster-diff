#!/usr/bin/env bash
set -u

BIN="./bin/cluster-diff"
TMP="tests/tmp_out"
rm -rf "$TMP"
mkdir -p "$TMP/dirA" "$TMP/dirB"

pass=0
fail=0

assert_eq() {
    local desc="$1" got="$2" exp="$3"
    if [ "$got" = "$exp" ]; then
        echo "  [PASS] $desc"
        pass=$((pass + 1))
    else
        echo "  [FAIL] $desc: expected '$exp', got '$got'"
        fail=$((fail + 1))
    fi
}

assert_contains() {
    local desc="$1" hay="$2" needle="$3"
    if echo "$hay" | grep -qF -- "$needle"; then
        echo "  [PASS] $desc"
        pass=$((pass + 1))
    else
        echo "  [FAIL] $desc: missing '$needle'"
        fail=$((fail + 1))
    fi
}

echo "=== 1. CLI Version & Help ==="
v_out=$($BIN --version)
assert_contains "version output" "$v_out" "cluster-diff v1.0.0"
$BIN --help >/dev/null
assert_eq "help exit 0" "$?" "0"

echo "=== 2. Text / Code Diff + Word Diff + Side-by-Side + HTML + JSON ==="
cat > "$TMP/a.txt" <<'EOF'
fn greet(name: string):
    println("Hello, " + name)
    return 1
EOF
cat > "$TMP/b.txt" <<'EOF'
fn greet(name: string):
    println("Hi, " + name)
    return 2
EOF

$BIN -q "$TMP/a.txt" "$TMP/a.txt"
assert_eq "identical text exit 0" "$?" "0"

out_txt=$($BIN --color never "$TMP/a.txt" "$TMP/b.txt")
rc=$?
assert_eq "diff text exit 1" "$rc" "1"
assert_contains "unified hunk header" "$out_txt" "@@ -1,3 +1,3 @@"
assert_contains "removed line" "$out_txt" "-    println(\"Hello, \" + name)"
assert_contains "added line" "$out_txt" "+    println(\"Hi, \" + name)"

sbs_out=$($BIN --color never -y "$TMP/a.txt" "$TMP/b.txt")
assert_contains "side-by-side separator" "$sbs_out" " | "

json_out=$($BIN --json "$TMP/a.txt" "$TMP/b.txt")
assert_contains "json mode text" "$json_out" "\"mode\":\"text\""
assert_contains "json added 2" "$json_out" "\"added\":2"

$BIN --html "$TMP/report.html" -q "$TMP/a.txt" "$TMP/b.txt" || true
assert_eq "html report created" "$(test -s "$TMP/report.html" && echo yes || echo no)" "yes"

echo "=== 3. Ignore Whitespace & Case ==="
printf "hello   world\n" > "$TMP/ws1.txt"
printf "HELLO world\n" > "$TMP/ws2.txt"
$BIN -q -w -i "$TMP/ws1.txt" "$TMP/ws2.txt"
assert_eq "ignore ws+case exit 0" "$?" "0"

echo "=== 4. Structural JSON Diff (Key-Order Independent) ==="
printf '{"a":1,"b":{"x":10,"y":20},"ts":100}\n' > "$TMP/j1.json"
printf '{"b":{"y":20,"x":10},"a":1,"ts":100}\n' > "$TMP/j2.json"
$BIN -q "$TMP/j1.json" "$TMP/j2.json"
assert_eq "reordered JSON keys identical" "$?" "0"

printf '{"b":{"y":99,"x":10},"a":1,"ts":200,"extra":true}\n' > "$TMP/j3.json"
jdiff=$($BIN --color never --ignore-key ts "$TMP/j1.json" "$TMP/j3.json")
assert_eq "JSON diff exit 1" "$?" "1"
assert_contains "JSON changed path" "$jdiff" "$.b.y: 20 -> 99"
assert_contains "JSON added path" "$jdiff" "$.extra = true"
if echo "$jdiff" | grep -qF '$.ts'; then
    echo "  [FAIL] JSON --ignore-key ts leaked"
    fail=$((fail + 1))
else
    echo "  [PASS] JSON --ignore-key ts ignored"
    pass=$((pass + 1))
fi

echo "=== 5. Structural YAML Diff ==="
cat > "$TMP/y1.yaml" <<'EOF'
app:
  name: web
  port: 8080
EOF
cat > "$TMP/y2.yaml" <<'EOF'
app:
  port: 9090
  name: web
  tls: true
EOF
ydiff=$($BIN --color never "$TMP/y1.yaml" "$TMP/y2.yaml")
assert_eq "YAML diff exit 1" "$?" "1"
assert_contains "YAML changed key" "$ydiff" "app.port: 8080 -> 9090"
assert_contains "YAML added key" "$ydiff" "app.tls: true"

echo "=== 6. CSV Keyed Diff ==="
cat > "$TMP/c1.csv" <<'EOF'
id,name,role
1,Alice,admin
2,Bob,user
3,Charlie,guest
EOF
cat > "$TMP/c2.csv" <<'EOF'
id,name,role
3,Charlie,guest
1,Alice,superadmin
4,Diana,user
EOF
cdiff=$($BIN --color never --key id "$TMP/c1.csv" "$TMP/c2.csv")
assert_eq "CSV keyed diff exit 1" "$?" "1"
assert_contains "CSV modified key=1" "$cdiff" "key=1 .role: admin -> superadmin"
assert_contains "CSV removed key=2" "$cdiff" "[REMOVED] key=2"
assert_contains "CSV added key=4" "$cdiff" "[ADDED]   key=4"

echo "=== 7. Visual Image Pixel Diff (PPM & PNG) ==="
python3 - <<'PY'
import zlib, struct

def write_png(path, w, h, fn):
    raw = bytearray()
    for y in range(h):
        raw.append(0)
        for x in range(w):
            r, g, b = fn(x, y)
            raw.extend((r, g, b))
    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xffffffff)
    ihdr = struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)
    idat = zlib.compress(bytes(raw))
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", idat) + chunk(b"IEND", b""))

write_png("tests/tmp_out/img1.png", 32, 32, lambda x, y: (40, 100, 200))
write_png("tests/tmp_out/img2.png", 32, 32, lambda x, y: (255, 100, 200) if (10 <= x < 14 and 10 <= y < 14) else (40, 100, 200))
PY

$BIN -q "$TMP/img1.png" "$TMP/img1.png"
assert_eq "identical PNG exit 0" "$?" "0"

idiff=$($BIN --color never --out-img "$TMP/diff_vis.png" "$TMP/img1.png" "$TMP/img2.png")
assert_eq "diff PNG exit 1" "$?" "1"
assert_contains "image changed px 16" "$idiff" "16 px"
assert_eq "visual diff PNG written" "$(test -s "$TMP/diff_vis.png" && echo yes || echo no)" "yes"

echo "=== 8. PDF Page-by-Page Text Diff ==="
python3 - <<'PY'
def write_pdf(path, pages):
    objs = []
    # 1: Catalog, 2: Pages, then per page: Page obj + Content obj
    kids = []
    idx = 3
    for txt in pages:
        page_id = idx
        cont_id = idx + 1
        kids.append(f"{page_id} 0 R")
        stream = f"BT /F1 12 Tf 72 720 Td ({txt}) Tj ET".encode()
        objs.append((page_id, f"<< /Type /Page /Parent 2 0 R /Contents {cont_id} 0 R >>".encode()))
        objs.append((cont_id, f"<< /Length {len(stream)} >>\nstream\n".encode() + stream + b"\nendstream"))
        idx += 2
    out = bytearray(b"%PDF-1.4\n")
    out.extend(b"1 0 obj << /Type /Catalog /Pages 2 0 R >> endobj\n")
    out.extend(f"2 0 obj << /Type /Pages /Kids [{' '.join(kids)}] /Count {len(kids)} >> endobj\n".encode())
    for oid, body in objs:
        out.extend(f"{oid} 0 obj\n".encode() + body + b"\nendobj\n")
    out.extend(b"%%EOF\n")
    with open(path, "wb") as f:
        f.write(out)

write_pdf("tests/tmp_out/p1.pdf", ["Invoice #1001", "Total: $50.00"])
write_pdf("tests/tmp_out/p2.pdf", ["Invoice #1001", "Total: $75.00"])
PY

pdiff=$($BIN --color never "$TMP/p1.pdf" "$TMP/p2.pdf")
assert_eq "PDF diff exit 1" "$?" "1"
assert_contains "PDF page 2 differs" "$pdiff" "=== Page 2 ==="
assert_contains "PDF old total" "$pdiff" "-Total: \$50.00"
assert_contains "PDF new total" "$pdiff" "+Total: \$75.00"

echo "=== 9. Directory Diff & Error Exit Code ==="
echo "same" > "$TMP/dirA/keep.txt"
echo "same" > "$TMP/dirB/keep.txt"
echo "old" > "$TMP/dirA/onlyA.txt"
echo "new" > "$TMP/dirB/onlyB.txt"
ddiff=$($BIN --color never --stat "$TMP/dirA" "$TMP/dirB")
assert_eq "dir diff exit 1" "$?" "1"
assert_contains "dir onlyA" "$ddiff" "Only in $TMP/dirA: onlyA.txt"
assert_contains "dir onlyB" "$ddiff" "Only in $TMP/dirB: onlyB.txt"

$BIN -q "$TMP/no_such_file_1" "$TMP/no_such_file_2"
assert_eq "missing file exit 2" "$?" "2"

echo "========================================"
echo "PASSED: $pass  FAILED: $fail"
if [ "$fail" -ne 0 ]; then
    exit 1
fi
echo "ALL CLUSTER-DIFF TESTS PASSED!"
