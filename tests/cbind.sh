#!/usr/bin/env bash
R=$(cd "$(dirname "$0")/.." && pwd)
ZARK=$(realpath "${ZARK:-$R/build/zark}")
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
fail() { echo "FAIL cbind: $*"; exit 1; }
command -v timeout >/dev/null || timeout() { shift; "$@"; }
copy() { cp -r "$1" "$2" && find "$2" -name .zark-cache -type d -prune -exec rm -rf {} +; }
native=
if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ]; then native=--native; fi
nohid() { sed -E -e 's/zark_(inl|var|bf)_[0-9a-f]{16}_/zark_\1_H_/g' -e 's/ZARK_USE_[0-9a-f]{16}_/ZARK_USE_H_/g' "$@"; }
cd "$T"
mkdir -p tests
copy "$R/tests/cbind" tests/

a64=0
case "$(uname -m)" in aarch64|arm64) a64=1 ;; esac
golden() {
    if [ "$1" = linux ] && [ -f "tests/cbind/$2.a64.out" ]; then echo "$2.a64"
    elif [ "$1" = macos ] && [ -f "tests/cbind/$2.a64mac.out" ]; then echo "$2.a64mac"
    elif [ "$1" = macos ] && [ -f "tests/cbind/$2.a64.out" ]; then echo "$2.a64"
    else echo "$2"; fi
}
hostos=linux
[ "$(uname -s)" = Darwin ] && hostos=macos
names="scalars structs params layout names consts clash shorten unions unionval fnptr flex ambig inline wrapfix align16 vars bits"
par() {
    if [ "${BASH_VERSINFO[0]}${BASH_VERSINFO[1]}" -lt 43 ]; then "$@"; return; fi
    while [ "$(jobs -rp | wc -l)" -ge "${PAR_JOBS:-$(nproc 2>/dev/null || echo 4)}" ]; do wait -n; done
    local k
    k=$(echo "$*" | tr ' ' .)
    ( "$@" > "par.$k.log" 2>&1 || touch "par.$k.failed" ) &
}
par_done() {
    wait
    for f in par.*.failed; do
        [ -e "$f" ] || continue
        cat "${f%.failed}.log"
        exit 1
    done
}
host() {
    local name=$1 flags="-fsigned-char" exp=$1
    [ "$name" = shorten ] && flags="$flags -fshort-enums"
    [ $a64 = 1 ] && exp=$(golden $hostos $name)
    timeout 20 "$ZARK" cbind "tests/cbind/$name.h" $flags > "$name.zk" 2> "$name.err" || fail "$name: exit $?: $(cat "$name.err")"
    diff -u <(nohid "tests/cbind/$exp.out") <(nohid "$name.zk") || fail "$name: output differs"
    diff -u "tests/cbind/$exp.err" "$name.err" || fail "$name: warnings differ"
    printf 'import "%s.zk";\nvoid main() {}\n' "$name" > "use_$name.zk"
    "$ZARK" ir "use_$name.zk" > /dev/null || fail "$name: bindings do not compile"
}
cross() {
    local os=$1 name=$2 flags="-fsigned-char" exp
    [ "$name" = shorten ] && flags="$flags -fshort-enums"
    exp=$(golden $os $name)
    timeout 20 "$ZARK" cbind "tests/cbind/$name.h" $flags --arch aarch64 --os $os > "a64_${os}_$name.zk" 2> "a64_${os}_$name.err" || fail "$name aarch64 $os: exit $?: $(cat "a64_${os}_$name.err")"
    diff -u <(nohid "tests/cbind/$exp.out") <(nohid "a64_${os}_$name.zk") || fail "$name aarch64 $os: output differs"
    diff -u "tests/cbind/$exp.err" "a64_${os}_$name.err" || fail "$name aarch64 $os: warnings differ"
    printf 'import "a64_%s_%s.zk";\nvoid main() {}\n' "$os" "$name" > "use_a64_${os}_$name.zk"
    "$ZARK" ir --arch aarch64 --os $os "use_a64_${os}_$name.zk" > /dev/null || fail "$name aarch64 $os: bindings do not compile"
}
for name in $names; do par host "$name"; done
if [ $a64 = 0 ]; then
    for os in linux macos; do
        for name in $names; do par cross "$os" "$name"; done
    done
fi
par_done

for sign in signed unsigned; do
    exp=out
    [ "$sign" = unsigned ] && exp=uout
    "$ZARK" cbind tests/cbind/charsign.h -f$sign-char > charsign.zk 2> charsign.err || fail "charsign $sign: exit $?: $(cat charsign.err)"
    diff -u <(nohid tests/cbind/charsign.$exp) <(nohid charsign.zk) || fail "charsign $sign: output differs"
    diff -u tests/cbind/charsign.err charsign.err || fail "charsign $sign: warnings differ"
done
exp=out
want="-56 -55 -56 -56 -56 97 -3 250 3 94 3 98 -56 -55 -54 -53"
if clang -E -dM -x c /dev/null | grep -q __CHAR_UNSIGNED__; then
    exp=uout
    want="200 201 200 200 200 97 -3 250 3 94 3 98 200 201 202 203"
fi
"$ZARK" cbind tests/cbind/charsign.h --inline-c charsign_inl.c > charsign.zk 2> /dev/null || fail "charsign: exit $?"
diff -u <(nohid tests/cbind/charsign.$exp) <(nohid charsign.zk) || fail "charsign: output differs for this target"
cat > use_charsign.zk <<'EOF'
import "charsign.zk";
void main() {
    cs v;
    const auto c = first("\xC8x".ptr);
    fill(&v, c);
    u8* rest = null;
    const auto n = count_ch("abc".ptr, &rest);
    println("{c} {add1(c)} {widen(c)} {v.c} {v.name[0]} {v.name[1]} {v.s} {v.u} {sneg(v.s)} {ubig(v.u)} {n} {*rest} {*gc_ptr()} {*gct_ptr()} {*gs_ptr()} {(*ga_ptr())[0]}");
}
EOF
for f in "" --llvm -O; do
    out=$("$ZARK" run $f use_charsign.zk tests/cbind/charsign.c charsign_inl.c 2>&1) || fail "charsign $f: run: $out"
    [ "$out" = "$want" ] || fail "charsign $f: got: $out"
done

printf 'import "params.zk";\ni32 inc(i32 x) { return x; }\nvoid set(cbs* c, vec3 v) { c.cb = inc; usev(&v[0]); }\nvoid main() { set(null, [1.0, 2.0, 3.0]); }\n' > call_params.zk
"$ZARK" ir call_params.zk > call.ll || fail "params: typed use does not compile"
grep -q "declare void @usev(ptr)" call.ll || fail "params: usev does not take a pointer"

"$ZARK" cbind tests/cbind/structs.h -fsigned-char -o out.zk 2> /dev/null || fail "-o: exit $?"
diff -u tests/cbind/structs.out out.zk || fail "-o: output differs"

printf '#if VAL != 3\n#error no\n#endif\nint v(void);\n' > flag.h
out=$("$ZARK" cbind flag.h -DVAL=3 2>&1) || fail "flags: exit $?: $out"
[ "$out" = "extern i32 v();" ] || fail "flags: got: $out"

if "$ZARK" cbind nosuch.h > /dev/null 2> err.txt; then fail "missing header: expected failure"; fi
grep -q "nosuch.h" err.txt || fail "missing header: clang message not shown: $(cat err.txt)"

printf 'import "consts.zk";\nvoid main() { println("{H1} {ALLONES} {TEXTP.len} {NEGF} {X1} {S2} {NAME}"); }\n' > use_consts2.zk
out=$("$ZARK" run use_consts2.zk 2>&1) || fail "consts: run: $out"
[ "$out" = "18446744073709551615 18446744073709551615 6 -1.5 -2147483648 -1 text" ] || fail "consts: got: $out"

printf '%s\n' "enum { HI = '\\377' };" "#define HC '\\377'" > chars.h
out=$("$ZARK" cbind chars.h -fsigned-char 2>&1) || fail "signed char: exit $?: $out"
[ "$out" = "$(printf 'const auto HI = -1;\nconst auto HC = -1;')" ] || fail "signed char: got: $out"
out=$("$ZARK" cbind chars.h -funsigned-char 2>&1) || fail "unsigned char: exit $?: $out"
[ "$out" = "$(printf 'const auto HI = 255;\nconst auto HC = 255;')" ] || fail "unsigned char: got: $out"

mkdir -p sysd sysd2
printf '#include <t.h>\n#define SYSM 1\n' > sysd/s.h
printf '#undef KEEP\n#define SYST 3\n' > sysd2/t.h
printf '#define KEEP 1\n#include <s.h>\n#define USE_SYSM (SYSM + 1)\n' > undef.h
out=$("$ZARK" cbind undef.h -isystem sysd -isystem sysd2 2>&1) || fail "system undef: exit $?: $out"
[ "$out" = "$(printf 'skipped KEEP: undefined in system header\nconst auto SYSM = 1;\nconst auto USE_SYSM = 2;')" ] || fail "system undef: got: $out"

printf 'typedef struct Col { unsigned char r, g, b, a; } Col;\ntypedef struct Vec { float x; int y; } Vec;\n#define LIT(t) (t)\n#define RED LIT(Col){ 255, 0, 0, 255 }\n#define HALF (Vec){ 0.5f, -1 + 3 }\n' > lit.h
printf 'import "lit.h" as l;\nvoid show(l::Col c) { println("{c.r} {c.g} {c.a}"); }\nvoid main() { show(l::RED); const auto h = l::HALF; println("{h.x} {h.y}"); }\n' > use_lit.zk
out=$("$ZARK" run use_lit.zk 2>&1) || fail "compound literal macro: $out"
[ "$out" = "$(printf '255 0 255\n0.5 2')" ] || fail "compound literal macro: got: $out"

mkdir -p libd
printf '#include "libconf.h"\n#include <stdio.h>\nint lib_f(void);\n' > libd/lib.h
printf '#define LIB_MAX 15\n' > libd/libconf.h
out=$("$ZARK" cbind lib.h -isystem libd 2>&1) || fail "system header with a config header: exit $?: $out"
[ "$out" = "$(printf 'const auto LIB_MAX = 15;\nextern i32 lib_f();')" ] || fail "system header with a config header: got: $out"
printf '#include <lib.h>\n#include <string.h>\n' > wrap.h
out=$("$ZARK" cbind wrap.h -isystem libd 2>&1) || fail "wrapper of system headers: exit $?: $out"
[ "$out" = "$(printf 'const auto LIB_MAX = 15;\nextern i32 lib_f();')" ] || fail "wrapper of system headers: got: $out"
printf '#define A "abc\n#define B "ok"\n' > unterm.h
out=$("$ZARK" cbind unterm.h 2>&1) || fail "unterminated string: exit $?: $out"
[ "$out" = "$(printf 'skipped A: not a constant\nconst auto B = "ok";')" ] || fail "unterminated string: got: $out"

cat > use_unions2.zk <<'EOF'
import "unions.zk";
void main() {
    auto u = U{};
    *u.as_d() = 2.5;
    setd(&u, 4.0);
    const auto d = *u.as_d();
    *u.as_i() = 41;
    const auto r = pass(u);
    U[3] arr;
    const auto picked = pick(&arr[0], 2) == &arr[2];
    handle_t h;
    *h.as_a() = 9;
    var_t v;
    v.tag = 2;
    *v.v.as_d() = 0.5;
    auto m = make_holder(6);
    const auto bd = mkbind(5);
    println("{d} {*r.as_i()} {picked} {hsum(h)} {vsum(v)} {m.k} {*m.u.as_y()} {m.pq.p} {m.pq.q} {bd.kind} {bd.v.as_p().x} {bd.v.as_p().y}");
    println("{csize(0)} {csize(1)} {csize(2)} {csize(3)} {csize(4)} {csize(5)} {csize(6)} {csize(7)} {csize(8)} {csize(9)} {csize(10)}");
    println("{sizeof(U)} {sizeof(small)} {sizeof(bytes)} {sizeof(holder)} {sizeof(ev)} {sizeof(handle_t)} {sizeof(var_t)} {sizeof(list)} {sizeof(cbu)} {sizeof(part)} {alignof(list)}");
}
EOF
if [ "$(uname -m)" = x86_64 ]; then
    out=$("$ZARK" run use_unions2.zk tests/cbind/unions.c 2>&1) || fail "unions: run: $out"
    [ "$out" = "$(printf '4 42 true 9 2.5 6 3 97 98 5 6 7\n8 2 3 12 16 8 16 32 8 16 8\n8 2 3 12 16 8 16 32 8 16 8')" ] || fail "unions: got: $out"

cat > use_layout2.zk <<'EOF'
import "layout.zk";
void main() {
    bits b;
    b.storage[0] = 0x0000000700000129;
    b.storage[1] = 3;
    ald a;
    a.storage[0] = 65;
    println("{takebits(b)} {takebitsp(&b)} {takeald(a)} {sizeof(usesbits)} {sizeof(bitu)} {sizeof(pkd)}");
}
EOF
    out=$("$ZARK" run use_layout2.zk tests/cbind/layout.c 2>&1) || fail "layout: run: $out"
    [ "$out" = "37151 37151 65 56 8 7" ] || fail "layout: got: $out"

cat > use_fnptr2.zk <<'EOF'
import "fnptr.zk";
i32 thrice(im* m) { return *m.as_i() * 3; }
void main() {
    auto h = mkp();
    im q;
    *q.as_i() = 20;
    const auto p = h.get();
    println("{h.cb(&q)} {p.x} {p.y} {callp(thrice, 5)} {sizeof(hasfp)} {sizeof(okfp)}");
}
EOF
    for f in $native --llvm; do
        out=$("$ZARK" run $f use_fnptr2.zk tests/cbind/fnptr.c 2>&1) || fail "fnptr $f: run: $out"
        [ "$out" = "40 7 8 16 16 16" ] || fail "fnptr $f: got: $out"
    done

cat > use_unionval2.zk <<'EOF'
import "unionval.zk";
void main() {
    ud a;
    *a.as_d() = 1.5;
    udi b;
    *b.as_i() = 41;
    uff c;
    *c.as_a() = 2.5;
    ufd d;
    *d.as_d() = 3.5;
    fi3 e;
    (*e.as_f())[0] = 1.0;
    (*e.as_f())[1] = 2.0;
    (*e.as_f())[2] = 3.0;
    dd f;
    (*f.as_d())[0] = 0.25;
    (*f.as_d())[1] = 0.5;
    sud g;
    g.k = 7;
    g.u = a;
    auto ra = put_ud(a);
    auto rb = put_udi(b);
    auto rc = put_uff(c);
    auto rd = put_ufd(d);
    auto re = put_fi3(e);
    auto rf = put_dd(f);
    auto rg = put_sud(g);
    println("{*ra.as_d()} {*rb.as_i()} {*rc.as_a()} {*rd.as_d()} {(*re.as_f())[0]} {(*re.as_f())[1]} {(*re.as_f())[2]} {(*rf.as_d())[0]} {(*rf.as_d())[1]} {rg.k} {*rg.u.as_d()}");
    println("{mix(c, 0.5, b, e, a, 3)} {sizeof(ud)} {sizeof(uff)} {sizeof(fi3)} {alignof(fi3)} {sizeof(dd)} {sizeof(sud)}");
}
EOF
    for f in $native --llvm -O; do
        out=$("$ZARK" run $f use_unionval2.zk tests/cbind/unionval.c 2>&1) || fail "unionval $f: run: $out"
        [ "$out" = "$(printf '2.5 42 3.5 4.5 2 4 6 1.25 2.5 8 2.5\n54.5 8 4 12 4 16 16')" ] || fail "unionval $f: got: $out"
    done
fi

cat > probe16.c <<'EOF'
#include <stdio.h>
#include <stddef.h>
#include "align16.h"
#define P(T) printf("%zu %zu ", sizeof(T), _Alignof(T))
int main(void) {
    P(struct a16); P(struct m16); P(struct pair16); P(struct dbl16); P(struct mix16); P(struct off16);
    P(union un16); P(struct has16); P(union hu); P(struct a32); P(struct big16);
    printf("%zu %zu %zu %zu\n", offsetof(struct m16, x), offsetof(struct mix16, n), offsetof(struct has16, p), offsetof(struct big16, c));
    return 0;
}
EOF
clang -I tests/cbind probe16.c -o probe16 || fail "align16: C probe"
cat > use_align16.zk <<'EOF'
import "align16.zk";
void main() {
    m16 m;
    mix16 x;
    has16 h;
    big16 b;
    const auto om = (&m.x as *u8 as i64) - (&m as *u8 as i64);
    const auto ox = (&x.n as *u8 as i64) - (&x as *u8 as i64);
    const auto oh = (&h.p as *u8 as i64) - (&h as *u8 as i64);
    const auto ob = (&b.c as *u8 as i64) - (&b as *u8 as i64);
    println("{sizeof(a16)} {alignof(a16)} {sizeof(m16)} {alignof(m16)} {sizeof(pair16)} {alignof(pair16)} {sizeof(dbl16)} {alignof(dbl16)} {sizeof(mix16)} {alignof(mix16)} {sizeof(off16)} {alignof(off16)} {sizeof(un16)} {alignof(un16)} {sizeof(has16)} {alignof(has16)} {sizeof(hu)} {alignof(hu)} {sizeof(a32)} {alignof(a32)} {sizeof(big16)} {alignof(big16)} {om} {ox} {oh} {ob}");
    a32 q;
    q.x = 5;
    h.k = 1;
    h.p.a = 2;
    h.p.b = 3;
    b.a = 1;
    b.b = 2;
    b.c = 3;
    un16 u;
    *u.as_l() = 7;
    println("{a32_x(&q)} {sum_has_p(&h)} {sum_big(&b)} {read_un16(&u)}");
}
EOF
for f in "" --llvm -O; do
    out=$("$ZARK" run $f use_align16.zk tests/cbind/align16.c 2>&1) || fail "align16 $f: run: $out"
    [ "$out" = "$(./probe16)
1005 1006 6 7" ] || fail "align16 $f: got: $out, C layout: $(./probe16)"
done
if [ "$(uname -m)" = x86_64 ]; then
    cat > use_align16v.zk <<'EOF'
import "align16.zk";
void main() {
    const auto p = mk_pair(4, 5);
    const auto d = mk_dbl(1.5, 2.0);
    mix16 m;
    m.d = 2.0;
    m.n = 40;
    println("{p.a} {p.b} {sum_pair(p)} {sum_dbl(d)} {d.x} {d.y} {sum_mix(m)}");
    auto u = mk_ud16(1.5, 2.25);
    auto x = mk_umix16(0.5, 7);
    println("{(*u.as_d())[0]} {(*u.as_d())[1]} {sum_ud16(u)} {x.as_s().x} {x.as_s().n} {sum_umix16(x)} {sum_od16(1, 2, 3, 4, 5, mk_od16(7, 8), 6)}");
}
EOF
    for f in $native --llvm -O; do
        out=$("$ZARK" run $f use_align16v.zk tests/cbind/align16.c 2>&1) || fail "align16 by value $f: run: $out"
        [ "$out" = "$(printf '4 5 45 5.5 1.5 2 42\n1.5 2.25 24 0.5 7 57 729')" ] || fail "align16 by value $f: got: $out"
    done
fi

cat > use_flex2.zk <<'EOF'
import "flex.zk";
void main() {
    o1 a;
    o1c b;
    const auto fa = (&a.f as *u8 as i64) - (&a as *u8 as i64);
    const auto fb = (&b.f as *u8 as i64) - (&b as *u8 as i64);
    println("{sizeof(f1)} {alignof(f1)} {sizeof(f1b)} {alignof(f1b)} {sizeof(f1c)} {alignof(f1c)} {sizeof(o1)} {alignof(o1)} {sizeof(o1c)} {fa} {fb} {sizeof(f2)}");
}
EOF
out=$("$ZARK" run use_flex2.zk 2>&1) || fail "flex: run: $out"
[ "$out" = "8 8 8 8 8 8 16 8 16 8 8 8" ] || fail "flex: got: $out"

"$ZARK" cbind tests/cbind/inline.h -fsigned-char --inline-c inline.c > /dev/null 2>&1 || fail "inline: exit $?"
sed "s|@DIR@|$(realpath "$T")|" tests/cbind/inline.c.out > inline.c.exp
diff -u <(nohid inline.c.exp) <(nohid inline.c) || fail "inline: C file differs"
for o in -O0 -O2; do
    clang -c $o -Wall -Wextra -Wno-unused-function -Wno-deprecated-non-prototype -Werror inline.c -o inline.o || fail "inline $o: C file does not compile cleanly"
done
cat > use_inline2.zk <<'EOF'
import "inline.zk";
i32 neg(i32 x) { return -x; }
void main() {
    pt p;
    p.x = 1;
    p.y = 2;
    pt_move(&p, 3, 4);
    i32[4] arr;
    arr[0] = 1;
    arr[1] = 2;
    arr[2] = 3;
    arr[3] = 4;
    const auto s = "hello".ptr;
    noop();
    println("{add(2, 3)} {half(5.0)} {nextp(&arr[0]) == &arr[1]} {slen(s)} {slen(skip(s, 2))} {next_color(BLUE)} {is_even(4)} {is_even(3)} {mask(255, 4)}");
    println("{p.x} {p.y} {forced(1)} {apply(neg, 5)} {sum4(&arr[0])} {quad(3)} {later(1)} {twice(21)} {sq(5)} {ident(7)}");
}
EOF
out=$("$ZARK" run use_inline2.zk inline.c 2> run.err) || fail "inline: run: $(cat run.err)"
[ "$out" = "$(printf '5 2.5 true 5 3 0 true false 15\n4 6 7 -5 10 12 101 42 25 7')" ] || fail "inline: got: $out"
if [ "$(uname -m)" = x86_64 ]; then
    printf 'import "inline.zk";\nvoid main() { const auto p = pt_make(8, 9); println("{p.x} {p.y}"); }\n' > use_inline3.zk
    for f in $native --llvm; do
        out=$("$ZARK" run $f use_inline3.zk inline.c 2> run.err) || fail "inline $f: run: $(cat run.err)"
        [ "$out" = "8 9" ] || fail "inline $f: got: $out"
    done
fi

"$ZARK" cbind tests/cbind/wrapfix.h -fsigned-char --inline-c wrapfix.c > /dev/null 2>&1 || fail "wrapfix: exit $?"
sed "s|@DIR@|$(realpath "$T")|" tests/cbind/wrapfix.c.out > wrapfix.c.exp
diff -u <(nohid wrapfix.c.exp) <(nohid wrapfix.c) || fail "wrapfix: C file differs"
for o in -O0 -O2; do
    clang -c $o -Wall -Wextra -Wno-unused-function -Werror wrapfix.c -o wrapfix.o || fail "wrapfix $o: C file does not compile cleanly"
done
printf 'import "wrapfix.zk";\nvoid main() { const a1 x = 4; println("{foo(x)} {type_(1)} {g(1)} {*cc("ab".ptr)} {vq(2)} {old(3)}"); }\n' > use_wrapfix.zk
out=$("$ZARK" run use_wrapfix.zk wrapfix.c 2> run.err) || fail "wrapfix: run: $(cat run.err)"
[ "$out" = "9 2 3 98 6 30" ] || fail "wrapfix: got: $out"

"$ZARK" cbind tests/cbind/vars.h -fsigned-char --inline-c vars.c > vars.zk 2> /dev/null || fail "vars: exit $?"
sed "s|@DIR@|$(realpath "$T")|" tests/cbind/vars.c.out > vars.c.exp
diff -u <(nohid vars.c.exp) <(nohid vars.c) || fail "vars: C file differs"
for o in -O0 -O2; do
    clang -c $o -Wall -Wextra -Werror vars.c -o vars.o || fail "vars $o: C file does not compile cleanly"
done
cat > use_vars2.zk <<'EOF'
import "vars.zk";
i32 twice(i32 x) { return x * 2; }
void main() {
    *counter_ptr() += 1;
    const auto t = table_ptr();
    t.a = 9;
    *hook_ptr() = twice;
    const auto a = arr_ptr();
    a[1] = 3;
    (*bytes_ptr())[0] = 4;
    *type_ptr() = 6;
    const auto h = *handle_ptr();
    println("{*counter_ptr()} {read_counter()} {t.b} {call_hook(21)} {(*names_ptr())[2][1]} {a[2]} {(*bytes_ptr())[2]} {h != null}");
}
EOF
for f in "" --llvm -O; do
    out=$("$ZARK" run $f use_vars2.zk vars.c tests/cbind/vardefs.c 2>&1) || fail "vars $f: run: $out"
    [ "$out" = "42 42913 2.5 42 119 30 250 true" ] || fail "vars $f: got: $out"
done
mkdir -p ivars
cp tests/cbind/vars.h tests/cbind/vardefs.c ivars/
printf 'import "vars.h" as v;\nvoid main() { *v::counter_ptr() = 2; println("{v::read_counter()}"); }\n' > ivars/m.zk
out=$(cd ivars && "$ZARK" run m.zk vardefs.c 2>&1) || fail "import_vars: $out"
[ "$out" = 2726 ] || fail "import_vars: got: $out"

mkdir -p uv
printf 'extern int missing_var;\nextern int present_var;\nextern int other_missing;\nint get_present(void);\nstatic inline int twice(int x) { return x * 2; }\n' > uv/uv.h
printf 'int present_var = 5;\nint get_present(void) { return present_var; }\n' > uv/uvdefs.c
printf 'import "uv.h";\nvoid main() { println("{twice(21)}"); }\n' > uv/none.zk
printf 'import "uv.h";\nvoid main() { *present_var_ptr() += 2; println("{get_present()} {twice(3)}"); }\n' > uv/one.zk
printf 'import "uv.h";\ni32 bump() { *present_var_ptr() += 1; return get_present(); }\n' > uv/lib.zk
printf 'import "uv.h";\nimport "lib.zk";\nvoid main() { println("{bump()} {twice(4)}"); }\n' > uv/two.zk
printf 'import "uv.h";\ntest "var" { *present_var_ptr() = 9; assert(get_present() == 9); }\ntest "inline" { assert(twice(2) == 4); }\n' > uv/t.zk
for f in "" --llvm -O; do
    out=$(cd uv && "$ZARK" run $f none.zk 2>&1) || fail "unused_vars $f: $out"
    [ "$out" = 42 ] || fail "unused_vars $f: got: $out"
    out=$(cd uv && "$ZARK" run $f one.zk uvdefs.c 2>&1) || fail "one_var $f: $out"
    [ "$out" = "7 6" ] || fail "one_var $f: got: $out"
    out=$(cd uv && "$ZARK" run $f none.zk 2>&1) || fail "unused_vars after one_var $f: $out"
    [ "$out" = 42 ] || fail "unused_vars after one_var $f: got: $out"
    out=$(cd uv && "$ZARK" run $f two.zk uvdefs.c 2>&1) || fail "two_files_var $f: $out"
    [ "$out" = "6 8" ] || fail "two_files_var $f: got: $out"
    (cd uv && "$ZARK" build $f none.zk -o none > /dev/null 2>&1 && ./none > /dev/null) || fail "unused_vars build $f"
    out=$(cd uv && "$ZARK" test $f t.zk uvdefs.c 2>&1) || fail "test_vars $f: $out"
done
cp uv/none.zk uv/swap.zk
out=$(cd uv && "$ZARK" run swap.zk 2>&1) || fail "swap none: $out"
cp uv/one.zk uv/swap.zk
out=$(cd uv && "$ZARK" run swap.zk uvdefs.c 2>&1) || fail "swap one: $out"
[ "$out" = "7 6" ] || fail "swap one: got: $out"
cp uv/none.zk uv/swap.zk
out=$(cd uv && "$ZARK" run swap.zk 2>&1) || fail "swap back: $out"
[ "$out" = 42 ] || fail "swap back: got: $out"
mkdir -p uvp/src
cp uv/uv.h uv/uvdefs.c uvp/
printf '[package]\nname = "uvp"\n\n[build]\nsources = ["uvdefs.c"]\ninclude = ["."]\n' > uvp/zark.toml
printf 'import "uv.h";\nvoid main() { *present_var_ptr() += 1; println("{get_present()}"); }\n' > uvp/src/main.zk
out=$(cd uvp && "$ZARK" run 2>&1) || fail "project_vars: $out"
[ "$out" = 6 ] || fail "project_vars: got: $out"

"$ZARK" cbind tests/cbind/bits.h -fsigned-char --inline-c bits_inl.c > bits.zk 2> /dev/null || fail "bits: exit $?"
sed "s|@DIR@|$(realpath "$T")|" tests/cbind/bits.c.out > bits.c.exp
diff -u <(nohid bits.c.exp) <(nohid bits_inl.c) || fail "bits: C file differs"
for o in -O0 -O2; do
    clang -c $o -Wall -Wextra -Werror bits_inl.c -o bits_inl.o || fail "bits $o: C file does not compile cleanly"
done
cat > use_bits2.zk <<'EOF'
import "bits.zk";
void main() {
    flags f;
    f.storage[0] = 0;
    f.storage[1] = 0;
    f.set_a(5);
    f.set_s(-7);
    f.set_on(true);
    f.set_wide(4886718345);
    f.set_h(-50);
    println("{f.get_a()} {f.get_s()} {f.get_on()} {f.get_wide()} {f.get_h()} {flags_sump(&f)}");
    f.set_a(9);
    f.set_s(17);
    f.set_wide(8589934595);
    println("{f.get_a()} {f.get_s()} {f.get_wide()}");
    flags g;
    flags_set(&g);
    println("{g.get_a()} {g.get_s()} {g.get_on()} {g.get_wide()} {g.get_h()}");
    outer o;
    o.f.storage[0] = 0;
    o.f.storage[1] = 0;
    o.f.set_h(12);
    o.n = 3;
    println("{o.f.get_h()} {flags_sump(&o.f)} {sizeof(flags)} {sizeof(outer)}");
}
EOF
for f in "" --llvm -O; do
    out=$("$ZARK" run $f use_bits2.zk bits_inl.c tests/cbind/bits.c 2>&1) || fail "bits $f: run: $out"
    [ "$out" = "$(printf '5 -7 true 4886718345 -50 4886718344500935\n1 -15 3\n6 -16 false 8589934591 63\n12 120000 16 24')" ] || fail "bits $f: got: $out"
done
if [ "$(uname -m)" = x86_64 ]; then
    cat > use_bits3.zk <<'EOF'
import "bits.zk";
void main() {
    flags f;
    f.storage[0] = 0;
    f.storage[1] = 0;
    f.set_a(5);
    f.set_s(-7);
    f.set_on(true);
    f.set_wide(4886718345);
    f.set_h(-50);
    auto m = flags_make();
    nib_t n;
    n.set_lo(10);
    n.set_hi(5);
    println("{flags_sum(f)} {m.get_a()} {m.get_s()} {m.get_on()} {m.get_wide()} {m.get_h()} {nib_val(n)} {n.get_lo()} {n.get_hi()}");
}
EOF
    for f in $native --llvm -O; do
        out=$("$ZARK" run $f use_bits3.zk bits_inl.c tests/cbind/bits.c 2>&1) || fail "bits by value $f: run: $out"
        [ "$out" = "4886718344500935 3 15 true 1 -64 90 10 5" ] || fail "bits by value $f: got: $out"
    done
fi

wt=i32
if clang -E -dM -x c /dev/null | grep -q __WCHAR_UNSIGNED__; then wt=u32; fi
"$ZARK" cbind tests/cbind/ctypes.h > ctypes.zk 2> ctypes.err || fail "ctypes: exit $?: $(cat ctypes.err)"
sed "s/@WCHAR@/$wt/g" tests/cbind/ctypes.out > ctypes.exp
diff -u ctypes.exp ctypes.zk || fail "ctypes: output differs"
diff -u tests/cbind/ctypes.err ctypes.err || fail "ctypes: warnings differ"
cat > use_ctypes.zk <<'EOF'
import "ctypes.zk";
void main() {
    i32[2] a;
    a[0] = 5;
    a[1] = 6;
    println("{sizes(1, -2, 3, -4, 5)} {wnext(65)} {flip(true)} {flip(false)} {both(true, true)} {both(true, false)} {vread(vptr(&a[0]))} {sizeof(sz)} {sizeof(w128)} {alignof(w128)}");
}
EOF
for f in "" --llvm -O; do
    out=$("$ZARK" run $f use_ctypes.zk tests/cbind/ctypes.c 2>&1) || fail "ctypes $f: run: $out"
    [ "$out" = "3 66 false true true false 6 72 16 16" ] || fail "ctypes $f: got: $out"
done
if [ "$(uname -m)" = x86_64 ]; then
    cat > use_ctypes2.zk <<'EOF'
import "ctypes.zk";
void main() {
    const auto v = mkbb(true, false);
    bbi w;
    w.x = false;
    w.y = true;
    w.n = 3;
    println("{v.x} {v.y} {bbsum(v, w)} {bbsum(mkbb(false, true), w)}");
}
EOF
    for f in $native --llvm -O; do
        out=$("$ZARK" run $f use_ctypes2.zk tests/cbind/ctypes.c 2>&1) || fail "ctypes by value $f: run: $out"
        [ "$out" = "true false 57 58" ] || fail "ctypes by value $f: got: $out"
    done
fi
if printf '#include <uchar.h>\n' | clang -E -x c - > /dev/null 2>&1; then
    "$ZARK" cbind tests/cbind/uchars.h > uchars.zk 2> uchars.err || fail "uchars: exit $?: $(cat uchars.err)"
    diff -u tests/cbind/uchars.out uchars.zk || fail "uchars: output differs"
    diff -u tests/cbind/uchars.err uchars.err || fail "uchars: warnings differ"
    printf 'import "uchars.zk";\nvoid main() { println("{widen16(65)}"); }\n' > use_uchars.zk
    out=$("$ZARK" run use_uchars.zk tests/cbind/uchars.c 2>&1) || fail "uchars: run: $out"
    [ "$out" = 65601 ] || fail "uchars: got: $out"
else
    echo "skip uchars: no <uchar.h>"
fi

for h in dupa dupb; do
    "$ZARK" cbind tests/cbind/$h.h --inline-c $h.c > $h.zk 2> /dev/null || fail "$h: exit $?"
done
printf 'import "dupa.zk" as a;\nimport "dupb.zk" as b;\nvoid main() { println("{a::dup(1)} {b::dup(2)} {b::dupb(3)}"); }\n' > use_dup.zk
out=$("$ZARK" run use_dup.zk dupa.c dupb.c 2> run.err) || fail "dup: run: $(cat run.err)"
[ "$out" = "2 3 8" ] || fail "dup: got: $out"

mkdir -p sysinc
printf 'struct inner { int a; };\n#define INNER 1\nint unused_inner(void);\n' > sysinc/inner.h
printf '#include <inner.h>\nint top(struct inner* p);\n' > sysinc/top.h
out=$("$ZARK" cbind top.h -isystem sysinc 2>&1) || fail "system dir: exit $?: $out"
[ "$out" = "$(printf 'struct inner { i32 a; }\nextern i32 top(inner* p);')" ] || fail "system dir: got: $out"

out=$("$ZARK" cbind flag.h -D VAL=3 2>&1) || fail "flags with a space: exit $?: $out"
mkdir -p spc
printf '#define SV 5\n' > spc/sv.h
printf 'import "sv.h";\nvoid main() { println("{SV}"); }\n' > use_sv.zk
out=$("$ZARK" run use_sv.zk -isystem spc 2>&1) || fail "import_isystem_pair: $out"
[ "$out" = 5 ] || fail "import_isystem_pair: got: $out"
out=$("$ZARK" run use_sv.zk -I spc 2>&1) || fail "import_I_space: $out"
[ "$out" = 5 ] || fail "import_I_space: got: $out"
out=$("$ZARK" cbind sv.h -I spc 2>&1) || fail "cbind -I space: exit $?: $out"

printf '#include <stdio.h>\nint put(FILE* f);\n' > file.h
"$ZARK" cbind file.h > file.zk 2> /dev/null || fail "FILE: exit $?"
printf 'import "file.zk";\nvoid main() { const auto n = put(null); }\n' > use_file.zk
"$ZARK" ir use_file.zk > /dev/null || fail "FILE: pointer type does not resolve"

for i in $(seq 1 20000); do
    if [ "$i" = 1 ]; then echo "#define M1 1"; else echo "#define M$i M$((i - 1))"; fi
done > chain.h
timeout 10 "$ZARK" cbind chain.h > chain.zk 2> chain.err || fail "chain: exit $?"
grep -qx "const auto M50 = 1;" chain.zk || fail "chain: M50 missing"
grep -qx "skipped M20000: expansion too deep" chain.err || fail "chain: M20000 not skipped: $(tail -1 chain.err)"

printf 'struct E {};\nstruct H { struct E a[1000000000]; };\nint f(struct H h);\n' > empty.h
timeout 5 "$ZARK" cbind empty.h > empty.zk 2>&1 || fail "empty array: exit $?"
grep -qx "extern i32 f(H h);" empty.zk || fail "empty array: f missing"

copy "$R/tests/cbind/interop" interop
for f in "" --llvm -O; do
    out=$(cd interop && "$ZARK" run $f main.zk lib.c -I. 2>&1) || fail "import_basic $f: $out"
    [ "$out" = "$(cat interop/main.out)" ] || fail "import_basic $f: got: $out"
done
if [ "$(uname -m)" = x86_64 ]; then
    for f in "" --llvm -O; do
        out=$(cd interop && "$ZARK" run $f byval.zk lib.c -I. 2>&1) || fail "import_byval $f: $out"
        [ "$out" = "3 1.5 4.5" ] || fail "import_byval $f: got: $out"
    done
fi

(cd interop && "$ZARK" cbind lib.h -I. --inline-c ../same.c > ../same.zk 2> /dev/null) || fail "import_same: cbind exit $?"
cached=$(grep -l "lib_magic" interop/.zark-cache/cbind/*.zk)
[ $(echo "$cached" | wc -l) -eq 1 ] || fail "import_same: expected one cached binding, got: $cached"
diff -u same.zk "$cached" || fail "import_same: cbind and import differ"
diff -u same.c "${cached%.zk}.c" || fail "import_same: inline C files differ"

(cd interop && "$ZARK" ir main.zk -I. > /dev/null) || fail "import_ir: zark ir failed"
printf 'import "lib.h" as lib;\ntest "magic" { assert(lib::lib_magic() == 42); assert(lib::scaled(1) == 42); }\n' > interop/t.zk
out=$(cd interop && "$ZARK" test t.zk lib.c -I. 2>&1) || fail "import_test: $out"
case "$out" in *"1 passed, 0 failed"*) ;; *) fail "import_test: got: $out" ;; esac

mkdir -p shim
. "$R/tests/compiler.sh"
real=$(compiler_path clang)
printf '#!/bin/sh\necho "$*" >> "%s/clang.log"\nexec "%s" "$@"\n' "$T" "$real" > shim/clang
chmod +x shim/clang
copy "$R/tests/cbind/interop" hit
(cd hit && PATH="$T/shim:$PATH" "$ZARK" run main.zk lib.c > /dev/null 2>&1) || fail "import_cache_hit: first run"
grep -q -- "-E" clang.log || fail "import_cache_hit: shim not used: $(cat clang.log)"
: > clang.log
out=$(cd hit && PATH="$T/shim:$PATH" "$ZARK" run main.zk lib.c 2>&1) || fail "import_cache_hit: second run: $out"
[ "$out" = "$(cat interop/main.out)" ] || fail "import_cache_hit: got: $out"
if grep -E -- "(^| )-E( |$)|fdump-record-layouts" clang.log; then fail "import_cache_hit: preprocessed again"; fi
if command -v python3 >/dev/null; then
    python3 - "$ZARK" zark2 <<'EOF' || fail "import_compiler_change: cannot patch the compiler"
import sys
b = open(sys.argv[1], "rb").read()
old = b'CBIND_SRC = embed("cbind.zk")'
assert b.count(old) == 1, b.count(old)
open(sys.argv[2], "wb").write(b.replace(old, b'CBIND_SRC = embed("cbind.zz")'))
EOF
    chmod +x zark2
    [ "$(uname -s)" = Darwin ] && codesign -f -s - zark2 2> /dev/null
    : > clang.log
    out=$(cd hit && PATH="$T/shim:$PATH" "$T/zark2" run main.zk lib.c 2>&1) || fail "import_compiler_change: $out"
    [ "$out" = "$(cat interop/main.out)" ] || fail "import_compiler_change: got: $out"
    grep -qE -- "(^| )-E( |$)" clang.log || fail "import_compiler_change: stale binding reused"
    [ $(ls hit/.zark-cache/cbind/*.zk | wc -l) -eq 2 ] || fail "import_compiler_change: expected two cached bindings: $(ls hit/.zark-cache/cbind)"
    : > clang.log
    (cd hit && PATH="$T/shim:$PATH" "$ZARK" run main.zk lib.c > /dev/null 2>&1) || fail "import_compiler_change: rerun"
    if grep -E -- "(^| )-E( |$)" clang.log; then fail "import_compiler_change: own binding not reused"; fi
else
    echo "skip import_compiler_change: python3 is not installed"
fi

sed 's/#define LIB_MAGIC 42/#define LIB_MAGIC 43/' hit/lib.h > hit/lib.h.new && mv hit/lib.h.new hit/lib.h
out=$(cd hit && "$ZARK" run main.zk lib.c 2>&1) || fail "import_header_edit: $out"
[ "$(echo "$out" | head -1)" = "43 interop 43 86" ] || fail "import_header_edit: got: $out"

mkdir -p "tw/my lib" tw/app/sub
cp interop/lib.h interop/lib.c "tw/my lib/"
printf 'import "../../my lib/lib.h";\ni32 from_sub() { return lib_magic() + 1; }\n' > tw/app/sub/plain.zk
printf 'import "lib.h" as other;\ni32 from_other() { return other::scaled(1); }\n' > tw/app/sub/other.zk
printf 'import "sub/plain.zk";\nimport "lib.h" as lib;\nimport "sub/other.zk";\nimport "lib.h" as again;\nvoid main() { println("{from_sub()} {from_other()} {lib::LIB_MAGIC} {again::sum_ints(2, 1, 2)} {LIB_NAME}"); }\n' > tw/app/main.zk
for f in "" --llvm; do
    out=$(cd tw/app && "$ZARK" run $f main.zk "../my lib/lib.c" "-I../my lib" 2>&1) || fail "import_twice $f: $out"
    [ "$out" = "43 42 42 3 interop" ] || fail "import_twice $f: got: $out"
done
[ $(ls tw/app/.zark-cache/cbind/*.zk | wc -l) -eq 1 ] || fail "import_twice: expected one cached binding: $(ls tw/app/.zark-cache/cbind)"
[ $(ls tw/app/.zark-cache/cbind/*.c | wc -l) -eq 1 ] || fail "import_twice: expected one inline C file: $(ls tw/app/.zark-cache/cbind)"

printf 'import "lib.h" as lib;\nimport "sub/plain.zk";\nvoid main() { println("{lib::LIB_MAGIC}"); }\n' > tw/app/bad.zk
if out=$(cd tw/app && "$ZARK" run bad.zk "../my lib/lib.c" "-I../my lib" 2>&1); then fail "import_alias_plain: expected failure"; fi
case "$out" in *"error: '../../my lib/lib.h' is imported as 'lib' elsewhere"*'import "../../my lib/lib.h" as lib;'*) ;; *) fail "import_alias_plain: got: $out" ;; esac

mkdir -p "inc dir"
printf 'import "nosuch.h";\nvoid main() {}\n' > use_missing.zk
out=$("$ZARK" run use_missing.zk "-Iinc dir" 2>&1); code=$?
[ $code = 1 ] || fail "import_missing: exit $code: $out"
case "$out" in *"error: cannot find C header 'nosuch.h'; searched: ., inc dir, "*/usr/include*) ;; *) fail "import_missing: got: $out" ;; esac

mkdir -p mf/src mf/inc
printf '#ifdef FEATURE\nint feature(void);\n#endif\n#if __STDC_VERSION__ == 201112L\n#define STDV 11\n#endif\n#define CFV CF\n' > mf/inc/feat.h
printf '#include "feat.h"\nint feature(void) { return 5; }\n' > mf/inc/feat.c
printf '[package]\nname = "mf"\n\n[build]\nsources = ["inc/feat.c"]\ninclude = ["inc"]\ndefines = ["FEATURE"]\nstd = "c11"\ncflags = ["-DCF=2"]\n' > mf/zark.toml
printf 'import "feat.h" as f;\nvoid main() { println("{f::feature()} {f::STDV} {f::CFV}"); }\n' > mf/src/main.zk
out=$(cd mf && "$ZARK" run 2>&1) || fail "import_manifest: $out"
[ "$out" = "5 11 2" ] || fail "import_manifest: got: $out"
out=$("$ZARK" run mf/src/main.zk 2>&1) || fail "import_manifest explicit file: $out"
[ "$out" = "5 11 2" ] || fail "import_manifest explicit file: got: $out"
if command -v python3 >/dev/null; then
    out=$(python3 "$R/tests/cbind/lsp.py" "$ZARK" "$T/mf/src/main.zk" "$T") || fail "lsp_manifest_flags: $out"
    [ -z "$out" ] || fail "lsp_manifest_flags: false diagnostics: $out"
    printf 'import "feat.h" as f;\nvoid main() { nope(); }\n' > mf/src/bad.zk
    out=$(python3 "$R/tests/cbind/lsp.py" "$ZARK" "$T/mf/src/bad.zk" "$T") || fail "lsp_manifest_flags bad: $out"
    case "$out" in *nope*) ;; *) fail "lsp_manifest_flags: no diagnostic for nope(): $out" ;; esac
else
    echo "skip lsp_manifest_flags: python3 is not installed"
fi
sed 's/defines = \["FEATURE"\]/defines = []/' mf/zark.toml > mf/zark.toml.new && mv mf/zark.toml.new mf/zark.toml
if out=$(cd mf && "$ZARK" run 2>&1); then fail "import_manifest: feature still bound without FEATURE"; fi

{
    printf 'import "lib.h" as lib;\nvoid main() {\n'
    for n in $(sed -n 's/^struct \([A-Za-z_0-9]*\) .*/\1/p' same.zk); do printf '    println("{sizeof(lib::%s)}");\n' "$n"; done
    printf '}\n'
} > interop/sizes.zk
{
    printf '#include <stdio.h>\n#include "lib.h"\nint main(void) {\n'
    for n in $(sed -n 's/^struct \([A-Za-z_0-9]*\) .*/\1/p' same.zk); do
        kind=struct
        grep -q "union $n " interop/lib.h && kind=union
        printf '    printf("%%zu\\n", sizeof(%s %s));\n' "$kind" "$n"
    done
    printf '    return 0;\n}\n'
} > interop/sizes.c
[ "$(grep -c sizeof interop/sizes.c)" -ge 3 ] || fail "sizeof_matches: too few structs"
clang interop/sizes.c -o sizes_c || fail "sizeof_matches: C program"
out=$(cd interop && "$ZARK" run sizes.zk 2>&1) || fail "sizeof_matches: $out"
[ "$out" = "$(./sizes_c)" ] || fail "sizeof_matches: zark $out vs C $(./sizes_c)"
copy "$R/tests/cbind/interop" cor
(cd cor && "$ZARK" run main.zk lib.c > /dev/null 2>&1) || fail "import_corrupt: first run"
zk=$(ls cor/.zark-cache/cbind/*.zk)
for damage in "cut $zk" "empty $zk" "copy $zk" "remove ${zk%.zk}.c" "empty ${zk%.zk}.c" "copy ${zk%.zk}.c"; do
    set -- $damage
    case "$1" in
        cut) head -c 100 "$2" > "$2.t" && mv "$2.t" "$2" ;;
        empty) : > "$2" ;;
        copy) cp cor/lib.c "$2" ;;
        remove) rm "$2" ;;
    esac
    out=$(cd cor && "$ZARK" run main.zk lib.c 2>&1) || fail "import_corrupt ($damage): $out"
    [ "$out" = "$(cat interop/main.out)" ] || fail "import_corrupt ($damage): got: $out"
done

mkdir -p sh/inc2 sh/d sh/q
printf '#include <dep.h>\n' > sh/d/a.h
printf '#define DEPV 1\n' > sh/inc2/dep.h
printf 'import "d/a.h";\nvoid main() { println("{DEPV}"); }\n' > sh/m.zk
out=$(cd sh && "$ZARK" run m.zk -Iinc1 -Iinc2 2>&1) || fail "import_shadow: $out"
[ "$out" = 1 ] || fail "import_shadow: got: $out"
mkdir -p sh/inc1
printf '#define DEPV 77\n' > sh/inc1/dep.h
out=$(cd sh && "$ZARK" run m.zk -Iinc1 -Iinc2 2>&1) || fail "import_shadow -I: $out"
[ "$out" = 77 ] || fail "import_shadow -I: stale binding: $out"
printf '#include "x.h"\n' > sh/q/b.h
printf '#define XV 1\n' > sh/inc2/x.h
printf 'import "q/b.h";\nvoid main() { println("{XV}"); }\n' > sh/n.zk
out=$(cd sh && "$ZARK" run n.zk -Iinc2 2>&1) || fail "import_shadow quote: $out"
[ "$out" = 1 ] || fail "import_shadow quote: got: $out"
printf '#define XV 5\n' > sh/q/x.h
out=$(cd sh && "$ZARK" run n.zk -Iinc2 2>&1) || fail "import_shadow quote: $out"
[ "$out" = 5 ] || fail "import_shadow quote: stale binding: $out"

mkdir -p shared
printf 'struct cm { int v; };\n' > shared/common.h
printf '#include "common.h"\nint fa(void);\n' > shared/a.h
printf '#include "common.h"\nint fb(void);\n' > shared/b.h
printf 'import "a.h";\nimport "b.h";\nvoid main() {}\n' > shared/m.zk
if out=$(cd shared && "$ZARK" run m.zk 2>&1); then fail "import_shared: expected failure"; fi
case "$out" in *"'a.h' and 'b.h' both declare 'cm'"*) ;; *) fail "import_shared: got: $out" ;; esac
case "$out" in *zark-cache*) fail "import_shared: names the cache: $out" ;; esac

mkdir -p vend/d1 vend/d2
printf 'static inline int tw(int x) { return x * 2; }\n' | tee vend/d1/v.h > vend/d2/v.h
printf 'import "d1/v.h" as p;\nimport "d2/v.h" as q;\nvoid main() { println("{p::tw(1) + q::tw(2)}"); }\n' > vend/m.zk
out=$(cd vend && "$ZARK" run m.zk 2>&1) || fail "import_vendored: $out"
[ "$out" = 6 ] || fail "import_vendored: got: $out"

printf 'import "stdio.h";\nvoid main() {}\n' > use_stdio.zk
if out=$("$ZARK" run use_stdio.zk -std=bogus 2>&1); then fail "import_bad_flag: expected failure"; fi
case "$out" in *bogus*) ;; *) fail "import_bad_flag: no clang error: $out" ;; esac
case "$out" in *"cannot find"*) fail "import_bad_flag: claims missing: $out" ;; esac
printf 'import "/nonexistent/x.h";\nvoid main() {}\n' > use_abs.zk
if out=$("$ZARK" run use_abs.zk 2>&1); then fail "import_abs_missing: expected failure"; fi
case "$out" in *"error: cannot find C header '/nonexistent/x.h'"*) ;; *) fail "import_abs_missing: got: $out" ;; esac
case "$out" in *searched*) fail "import_abs_missing: lists search dirs: $out" ;; esac

if [ "$(id -u)" != 0 ]; then
    mkdir -p unr
    printf 'int un(void);\n' > unr/un.h
    printf 'import "un.h";\nvoid main() {}\n' > unr/m.zk
    (cd unr && "$ZARK" build m.zk -o m > /dev/null 2>&1) || fail "import_unreadable: first run"
    chmod 000 unr/un.h
    if out=$(cd unr && "$ZARK" build m.zk -o m 2>&1); then fail "import_unreadable: expected failure"; fi
    chmod 644 unr/un.h
    case "$out" in *"un.h"*"Permission denied"*) ;; *) fail "import_unreadable: got: $out" ;; esac
fi
echo "ok   cbind"
