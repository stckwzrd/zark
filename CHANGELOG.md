# Changelog

All notable changes to Zark. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and the version follows [SemVer](https://semver.org/): the compiler, the language
and the standard library share one version, and a `-pre` suffix means the checks
and the standard library may still change before the release.

## [Unreleased]

### Fixed
- An unterminated `/*` comment is an error. It used to be accepted and silently dropped the rest
  of the file.

## [0.6.0-pre.3] - 2026-12-01

Fixes found by writing small real programs against SQLite, zlib, libcurl, raylib and Dear ImGui with SDL.

### Changed
- A function, struct, constant or type alias of your program hides a prelude declaration of the
  same name (`run`, `min`, `env`, `struct Proc`); the prelude and the std modules keep theirs.
  `Fmt`, `Writer`, `Option`, `Poll`, `Context` and `__` names cannot be hidden.
- `const auto x = <constant integer expression>;` inside a function is an untyped constant like a
  top-level one, so `const auto flags = c::A | c::B;` passes to an `i32` parameter.
- C and C++ imports bind a system header that a bound header includes in quotes (`zconf.h` from
  `zlib.h`) and the system headers that your own wrapper header includes directly, so SDL and
  OpenGL can share one namespace. The C and C++ standard libraries and POSIX are never bound this way.
- Macros that expand to a compound literal of numbers (`RAYWHITE`) and float constants with an
  `f` suffix (`PI`) are bound.
- `zark cbind` inside a project uses the include directories, defines, `std` and `by_value` of
  `zark.toml`, and knows `--help`.
- A git dependency's `std` key is applied, and the C sources of dependencies compile without
  warnings.
- `str_split`, `str_fields`, `str_lines` and `utf8_runes` work in `for` loops.

### Fixed
- `read_file` returned an empty string for files that report no size (`/proc`, `/sys`, pipes).
- `Allocator.grow` to a smaller size copied past the new buffer.
- The C++ binder hung on `typedef enum E {...} E;` and skipped a struct declared ahead inside
  `extern "C"` (both in SDL2).
- Every error shows its source line, module names print with `::`, and calling a field, storing
  a local's address and using a module name like a variable say what to do.
- `zark new` names the program after the project.
- C++ headers did not bind with clang 18 (Ubuntu 24.04): the binder now drops
  `-skip-function-bodies` when clang does not know it.

## [0.6.0-pre.2] - 2026-11-30

One way to write each thing. The old spellings are compile errors that say what to write.

### Added
- A package manager: `zark.lock` and the `zark fetch`, `update`, `add` and `remove` commands.
  A git dependency can carry C headers and sources; a dependency without `rev` follows the
  default branch; duplicate, conflicting or mismatched dependency urls are rejected.
- Iterator loops and paired loops over a container.
- `import "std/builtin" as builtin;` gives the target and build mode as constants, and
  `comptime if` picks a branch by them.
- Standard library: `Box`, `Rc` and `Weak` (`std/smart`); `Deque`, `LinkedList`, `BitSet`
  and `Pool` (`std/collections`); `Arc` with weak references, `RwLock`, `Semaphore`,
  `Locked`, `AtomicBool`, `AtomicU` and `Channel.try_send` (`std/thread`); composable, buffered and bounded readers
  and streaming file and binary I/O (`std/io`, `std/file`, `std/binary`); a streaming CSV
  reader and writer (`std/csv`); hex and padded Base64 (`std/encoding`); child process
  management (`std/os`).
- The language server shows the compiler's type of a local.

### Changed
- `::` names what belongs to a type, module or enum (`List<i64>::init`, `Color::Red`,
  `net::connect`); `.` reaches into a value and through a pointer. `->` for members is gone,
  and `.` after a type or `::` after a value is an error.
- A variant is always written with its type: `Color::Red`, `Shape::Circle(r)`, `x is Shape::Empty`.
  The type arguments of a generic union can be left out when the context gives them (`Poll::Ready(v)`).
- `match (x)` takes its value in parentheses, like `if` and `while`.
- `null` only; `nullptr` is gone.
- A range loop is `for (auto i : a..b)`; the C form `for (T i = a; i < b; i++)` is gone.
- An arm of a `match` statement ends with `;` (nothing after a block); the arms of a `match`
  expression are separated by `,`.
- `print`, `println`, `eprint`, `eprintln`, `panic`, `bprint` and `sprint` take one string:
  `println("{a} {b}")` instead of `println(a, b)`. `comptime` now works inside the braces.
- A method is declared inside its struct; `R T::m()` outside the struct is only for another file.
- Build modes are the default (checked), `-O` (checked, optimized) and `--release`. `--fast`,
  `--fast-math`, `--no-safety` and `--check-overflow` are gone, and so are the `std/builtin`
  constants `fast` and `overflow_checks`.
- A typed sema layer checks every expression, and function bodies go to the backends as
  instructions instead of IR text. Arena chunks grow and large ones use huge pages, so the
  compiler builds itself about 30% faster.

### Fixed
- Inside a method, a bare field name (`l` instead of `this.l`) skipped the checks for copying or
  moving a resource out from behind a pointer.
- Inside a module, a bare field name that matched a function of the module called the function.
- A union pattern or `x is T::V` accepted a variant of another type with the same variant name.
- A field or variant declared twice is an error.

## [0.6.0-pre] - 2026-11-27

A soundness release: the ownership checker no longer accepts two ways to end up
with two owners of the same resource, and an error inside a generic says which
generic it came from.

### Fixed
- `l[i]` and `List.get(i)` with a runtime index on a resource element were a
  bitwise copy while the container still owned the value (#78). They are
  rejected now. A constant index rooted in a local is still tracked; `at(i)`
  borrows, `pop`/`remove_at`/`swap_remove` move an element out, and
  `move_out(&x)` is the explicit escape for code outside the container.
- `for (auto x : list_of_lists)` copied each resource element (#58). The loop
  variable is now a non-owning copy: it can be read and borrowed, but not moved
  out and not mutated through an `invalidates` method (the copy's header would
  change while the container still points at the old buffer).
- `match (u)` on a resource union, `x orelse d` and `x catch d` on a resource
  optional or error union, and a closure that captures a `for` loop variable
  all copied the payload out while the container still owned it (the same class
  as #58). `match` and the unwrap now consume the operand, and a closure cannot
  capture the non-owning loop copy.
- Copying or moving a resource out of a place reached through a pointer or a
  slice (`this->l`, `hp->l`, `s[0]`, `(*p).l`) was a bitwise alias the checker
  wrongly treated as a move. It is rejected now, like `*p`; a field or constant
  index of a local value (`h.l`, `l.items[0]`) still moves. `Map.get` and
  `Map.get_or` are rejected for a resource value (as `List.get` is); borrow with
  `get_ptr(key)`.
- An error inside a generic or prelude function now prints a note naming it
  (`List.get`), because the source location alone points at `<std>`.

### Changed
- `List.pop`, `remove_at`, `swap_remove`, `take` and `clear` are declared
  `invalidates`, which is what they always did.
- The native backend emits one `jno` for a checked signed `+`/`-` (64-bit
  only; narrower types keep the sign trick) and drops unreachable blocks.
  Range facts remove checks that provably cannot fire.
- `zark version` and `zark --version` print the version.

### Reproducible
- The seed reproduces stage 2 byte for byte; stage2 == stage3 and
  native2 == native3 after `./bootstrap.sh`.

## [0.5.0]
- Own x86-64 backend and ELF writer (the default); the native-built compiler
  reaches its own fixed point.

## [0.4.0]
- Self-hosted compiler (stage2 == stage3); `is`, `eprint`, `embed`.

## [0.3.0]
- Files, processes, `sprint`, format specs, `type` aliases, `Arena`,
  self-hosted lexer.

## [0.2.0]
- No hidden allocations, `Allocator`, `*void`, function pointers, tagged
  unions, `..` in literals, `alignof`, `errdefer` on runtime errors.
