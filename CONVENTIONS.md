# Zark conventions

How Zark code is written, and how the language and the standard library grow without growing a second way to say the same thing. [SPEC.md](SPEC.md) is the contract; this page is the house style and the rules for changes.

## The rule

**One way to do each thing.** A new spelling for something the language can already say is not added. When a form is replaced, the old one becomes a compile error that shows the new spelling. Two accepted spellings are never kept, not even for a transition period.

## Writing Zark

| What | Write | Not |
|---|---|---|
| a member of a type, module or enum | `List<i64>::init(a)`, `Color::Red`, `net::connect(...)` | `List<i64>.init`, `net.connect` |
| a member of a value, also through a pointer | `p.x`, `list.push(1)` | `p->x`, `p::x` |
| a variant | `Shape::Circle(r)`, `x is Shape::Empty`; the type arguments of a generic union may be left out (`Poll::Ready(v)`) | `.Circle(r)`, `x is .Empty` |
| a match | `match (x) { ... }`; a statement arm ends with `;` (nothing after a block), expression arms are separated by `,` | `match x { ... }`, `A => f(),` in a statement |
| the empty pointer or optional | `null` | `nullptr` |
| printing and formatting | one string: `println("{a} {b}")`, `bprint(buf[..], "{x:08X}")` | `println(a, b)`, `println(x)` |
| a method | inside the struct; `R T::m()` only in another file, to split a big type | `R T::m()` next to `struct T` |
| a field inside a method | the bare name `x`; `this.x` only when a local hides the field | |
| a binding | `T x = e;` when the type helps the reader, `auto x = e;` otherwise; `const` for what does not change | |
| a failure | `!T`, `return error.Name;`, `?` to pass it on, `catch` to handle it | sentinel values, `-1` for "not found" (use `?T`) |
| an optional value | `?T`, `null`, `orelse` | |
| a conversion | `as`, only where no implicit conversion exists (SPEC §0) | |
| a loop | `for (auto x : xs)`, `for (auto i : 0..n)`, `for (auto [i, x] : xs)`; `while (c)` for the rest | `for (i64 i = 0; i < n; i++)` |

## Naming

- Types, enum and union variants, error names: `PascalCase` (`HashMap`, `Kind::File`, `error.NotFound`).
- Functions, methods, fields, locals, module import names: `snake_case`.
- Constants: `UPPER_CASE` (`PI`, `MSG_NOSIGNAL`).
- An import name is short and matches the file: `import "std/fs" as fs;`.

## The shape of a library API (std and packages)

- Memory comes only through an `Allocator` parameter, the first one, named `a`. A container takes it in `init` and gives everything back in `deinit`.
- A function that can fail returns `!T`. A panic is only for a programming error (an index out of range, an overflow), never for bad input or a missing file.
- A resource type has `static Self init(...)`, a consuming `deinit() move` (or `close() move`), and `clone()` for a real copy. Methods that return pointers into it are `borrows`; methods that may move or free its memory are `invalidates`. The checks rely on these words.
- A plain function when there is no state to keep. No wrapper types, builders or option structs for one or two parameters.
- Every public function has a `test "..."` block (under `tests/std/` for std) and a line in the guide (`stdlib` or `std-modules`, English and Russian).

## Where a new feature goes

Stop at the first step that works:

1. **It can already be written.** Then show the idiom in the guide (`idioms`, `cookbook`) and add nothing.
2. **A library.** A function or type in `std/`, in plain Zark.
3. **The runtime.** A helper in `std/rt.c` (the two-step seed rule in [BOOTSTRAP.md](BOOTSTRAP.md)).
4. **The language.** Only when 1-3 cannot do it, and only with the owner's approval.

The compiler knows only the names listed in SPEC §6, and `tests/no_magic_names.sh` keeps it that way. A feature that needs the compiler to know a library name is redesigned until it does not.

## Changing the language

A change is complete when all of this is in one branch:

1. **Approval.** An issue or PR text with the problem, the new form, why a library cannot do it, and what it replaces. The owner approves it before the work starts.
2. **SPEC.md** describes the new form, and §0 still holds: one way to do each thing.
3. **The replaced form is rejected** with a message that shows the new spelling, pinned by a test in `tests/errors/` with its `.err` file.
4. **Existing code is converted:** `selfhost/`, `std/`, `examples/`, `tests/`, the guide (English and Russian), README and SPEC. So is every generator that writes Zark: the C and C++ binders, the format thunks in `gen_fmt.zk`, the fuzzers in `tools/`, and the shell tests.
5. **New syntax or a new `vrt_*` symbol** follows the two-step seed rule.
6. **The guide, the editor grammar and snippets, LSP completion and CHANGELOG.md** are updated.
7. **The full matrix is green:** `./bootstrap.sh` (both fixed points), `FLAGS=--llvm tests/run.sh`, `FLAGS=-O tests/run.sh`, and `node docs-src/build.js` with no PROBLEMS.

A bug fix in an existing check is not a language change, but a rule that changes what is accepted goes into SPEC.md in the same branch.

## Never added

- A second spelling, an alias keyword or an alias operator.
- A hidden allocation, hidden control flow, exceptions, or implicit conversions beyond SPEC §0.
- Inheritance of implementation, macros, a garbage collector.
- A build flag that changes what a program means. There are three modes: the default (checked), `-O` (checked, optimized) and `--release` (unchecked).
