---
title: Cheat sheet
order: 44
section: Reference
description: All of Zark's syntax on one page: tables and short examples for quick lookup
---

A short memo. Details on each topic are behind the links.

## A program

```zark run
void main() {
    println("Hello, Zark!");
}
```

| Command | What it does |
|---|---|
| `zark run f.zk [-- args]` | build and run |
| `zark build f.zk [-o out] [--release]` | build an executable |
| `zark test f.zk` | run the `test` blocks |
| `zark fmt [--check] f.zk` | format |
| `zark lsp` | the language server |
| `zark ir f.zk` | show the LLVM IR |

See [installation](getting-started.md) and [tooling](tooling.md).

## Lexical structure

| | |
|---|---|
| comments | `// line`, `/* block */` |
| end of a statement | `;` (not needed after the `}` of a block) |
| numbers | `42`, `0xff`, `0b101`, `0o17`, `1_000`, `3.14`, `1e9` |
| character | `'a'` is a `u8` number |
| strings | `"text"`, escapes `\n \t \r \0 \e \\ \" \' \{ \}` |
| interpolation | `"x = {expr}"`, literal braces `{{` `}}` |

See [lexical structure](lexical.md).

## Types

| | |
|---|---|
| integers | `i8 i16 i32 i64 isize`, `u8 u16 u32 u64 usize` |
| floating-point | `f32 f64` |
| other | `bool`, `void`, `str` (= `u8[]`) |
| pointer | `T*`, `void*`, `null` |
| slice / array | `T[]`, `T[N]` |
| error / optional | `!T`, `?T` |
| functions | `fn(A, B) -> R`, closure `fn[](A) -> R` |
| alias | `type Name = Type;` |
| SIMD | `f32x4`, `i32x8`, `u8x16`: `f32x4(a, b, c, d)`, `f32x4(x)`, `v[i]` |

See [types](types.md).

## Variables

```zark run
const auto N = 4 * 2;
i64 counter = 0;

void main() {
    const auto a = 10;
    i64 b = 20;
    b += a;
    i32 zero;
    counter += 1;
    println("{a} {b} {zero} {N} {counter}");
}
```

A variable is mutable, `const` makes it immutable, `auto` infers the type, and without a value it is zero. See [variables](variables.md).

## Operators

| | |
|---|---|
| arithmetic | `+ - * / %`, `-x` (overflow and division by zero panic) |
| wrapping | `+% -% *%` (never panic) |
| comparison | `== != < <= > >=` |
| logic | `&& \|\| !` (lazy, `bool` only) |
| bits | `& \| ^ ~ << >>` |
| assignment | `= += -= *= /= %= \|= &= ^= <<= >>=`, `x++`, `x--`, `_ = expression` |
| conversion | `x as T` |
| pointers | `&x`, `*p`, `p[i]`, `p + n`, `p.field` |
| slices | `x[a..b]`, `x[a..]`, `x[..b]`, `x[..]` |
| variant test | `x is Type::Variant` |
| error / optional | `f()?`, `f() catch v`, `f() catch \|e\| { ... }`, `x orelse v` |

Precedence, from weak to strong: `catch`/`orelse`, `||`, `&&`, comparisons, `|`, `^`, `&`, shifts, `+ -`, `* / %`, `as`, unary, postfix. See [operators](operators.md).

## Control flow

```zark run
void main() {
    const auto n = 7;
    if (n > 5) { println("big"); } else { println("small"); }

    auto i = 0;
    while (i < 2) { i += 1; }

    for (auto k : 0..3) { print("{k} "); }
    println("");
    for (auto [idx, v] : [10, 20]) { print("{idx}={v} "); }
    println("");

    const auto word = match (n) {
        1, 2 => "few",
        _ => "many",
    };
    println("{word} {i}");
}
```

| | |
|---|---|
| `if (c) { } else if (c) { } else { }` | the condition is `bool` only, the braces are mandatory |
| `while (c) { }` | a loop |
| `for (auto i : a..b) { }` | `a` inclusive, `b` not |
| `for (auto x : seq) { }`, `for (auto [i, x] : seq) { }` | an array, slice, `List` |
| `break`, `continue`, `return [e]` | exits; `outer: for ...` with `break outer;` leaves an outer loop |
| `match (v) { pat => e, ... }` | values, enums, strings, unions; `_` is the rest |
| `defer stmt`, `errdefer stmt` | run when leaving the block (`errdefer` only on an error) |

See [control flow](control-flow.md).

## Functions

```zark run
i64 add(i64 a, i64 b) { return a + b; }
template<T: Ord> T largest(T a, T b) { if (a > b) { return a; } return b; }

void main() {
    const auto k = 10;
    const auto plus = [&k](i64 x) -> i64 { return x + k; };
    println("{add(1, 2)} {largest(3, 9)} {plus(5)}");
}
```

| | |
|---|---|
| declaration | `Result name(Type p) { }` |
| generic | `template<T: Ord> T name(T x)`, constraints `Eq Ord Num Int Float` |
| explicit type | `name<i64>(...)` |
| closure | `[&capture](i64 x) -> i64 { }`, lives only down the stack |
| C | `extern i64 f(i64 x);`, `export void g() { }` |

See [functions](functions.md).

## Structs, unions, enums

```zark run
struct Point {
    i64 x;
    i64 y;
    static Self new(i64 x, i64 y) { return Self{ .x = x, .y = y }; }
    i64 sum() { return x + y; }
}
enum Color { Red, Green }
union Shape { f64 Circle; Empty; }

void main() {
    const auto p = Point::new(1, 2);
    const Color c = Color::Green;
    const Shape s = Shape::Circle(2.0);
    println("{p.sum()} {c} {s}");
    match (s) {
        Shape::Circle(r) => println("r = {r}");
        Shape::Empty => {}
    }
}
```

| | |
|---|---|
| literal | `P{ .x = 1, .y = 2 }`, `P{ .x = 1 }` (the rest zeroed), `P{}` |
| method | inside `struct`: `void m() { ... }`, `this` is a pointer |
| static | `static Self new() { ... }`, called as `P::new()` |
| enum | `Color::Red`; `as i64` |
| union | `Shape::Circle(payload)`, `Shape::Empty`; `match` with binding |
| generic | `struct Pair<A, B> { ... }`, `Pair<i64, str>{ ... }` |

See [structs, unions and enums](structs-unions-enums.md).

## Errors and optionals

```zark run
!i64 half(i64 n) {
    if (n % 2 != 0) { return error.Odd; }
    return n / 2;
}

?i64 find(i64[] xs, i64 v) {
    for (auto [i, x] : xs) { if (x == v) { return i; } }
    return null;
}

void main() {
    println("{half(8) catch 0} {half(7) catch 0}");
    println("{find([4, 5], 5) orelse -1}");
}
```

See [errors and optional values](errors-and-optionals.md).

## Memory

| | |
|---|---|
| allocators | `c_allocator()`, `FixedBuf::init(buf).allocator()`, `Arena::init(parent).allocator()` |
| allocate | `a.alloc<T>(n)?`, `a.create<T>()?`, `a.dup(s)?` |
| free | `a.free(s)`, `a.destroy(p)`, `arena.deinit()` |
| pattern | `auto x = a.alloc<T>(n)?;` and right away `defer a.free(x)` |
| ownership | `void deinit() move { ... }`, `void f(move T* p)`: the variable is dead after the call |
| borrows | `T* at(i64 i) borrows { ... }`, `!void push(T v) invalidates { ... }` |
| resource type | `owned struct Thread { ... }`: must be joined or handed on in every scope |
| compile time | `comptime f(3)`, `const auto T = comptime make_table();`, `comptime assert(sizeof(S) == 16);` |

See [memory](memory.md).

## Collections

```zark run
!void main() {
    auto xs = List<i64>::init(c_allocator());
    defer xs.deinit();
    xs.push(3)?;
    xs.push(1)?;
    xs.sort();
    println("{xs.slice()}");

    auto m = Map<i64>::init(c_allocator());
    defer m.deinit();
    m.put("a", 1)?;
    println("{m.get("a")?} {m.has("b")}");
}
```

See [collections](collections.md).

## Strings and output

| | |
|---|---|
| output | `print`, `println`, `eprint`, `eprintln` |
| into a buffer | `bprint(buf[..], "...")?`, `sprint(&list, "...")?` |
| formats | `{x:x}` `{x:08X}` `{x:6}` `{x:-6}` `{f:.2}` `{f:e}` `{c:c}` |
| strings | `s.len`, `s[i]`, `s[a..b]`, `==`, `str_find`, `str_trim`, `parse_int` |
| panic | `panic("msg {x}")`, `assert(cond)` |

See [strings](strings.md).

## Modules and C

```text
import "util.zk";                 names go into the common namespace
import "util.zk" as u;            u::name
zark run main.zk lib.c x.cpp -lm  C and C++ together
```

See [modules](modules.md) and [C](c-interop.md).

## Tests

```zark test
test "arithmetic" {
    assert(1 + 1 == 2);
}
```

`zark test main.zk`. See [testing](testing.md).

## Pitfalls in one line

- A literal outside the range of its type is a compile error, and integer overflow is a panic in a safe build (use `+%`, `-%`, `*%` to wrap on purpose; `--release` removes the check).
- Integer division by zero is a panic (in `--release` it is not checked).
- `catch` and `orelse` take everything to the right: use parentheses.
- `{` in a string is an interpolation, a literal brace is `{{`.
- A closure must not outlive the variables it captures; a function without a `return` on every path does not compile.
- Your own `min`, `run`, `env` or `struct Proc` hide the prelude's in your files; the prelude and std modules keep theirs.

The full list: [pitfalls and FAQ](gotchas.md).
