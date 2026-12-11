# Xeno.pm

Before I repeat bad ideas from my first attempt, let me set out with a plan.

---

## Overview & Goals

**Xeno** is a cross-ecosystem package resolver, sandboxed build system, and artifact metadata engine written in modern Perl (`v5.40+`). It serves four primary consumers from a single unified resolution model:

1. **CLI:** `xeno install cmake`, `xeno info --cflags libsdl3`, `xeno info --depgraph libsdl3`, `xeno info --json ninja`, `xeno install xrepo::libsdl3`, `xeno search zlib`, `xeno list`, `xeno repo add`, `xeno export/import`, `xeno exec ninja -- --version`, `xeno env libsdl3`
2. **FFI** (`Affix`, `FFI::Platypus`, etc.): Direct resolution of shared library paths (`.so`, `.dylib`, `.dll`) and runtime library dependencies (`Xeno->activate_env($receipt)`).
3. **XS** (`ExtUtils::MakeMaker`, `Module::Build`): Compiler flags, include paths, link flags (including `rpath`), static/shared archives, and build tools matching Perl's compiled ABI (`Xeno->xs_args(...)`).
4. **One-liners & scripts:** `perl -MXeno -e 'install "ninja"'`

### Initial Goals

- **Zero-prerequisite bootstrap:** Out of the box, Xeno requires only Perl `v5.40` core (with OS fallback via `curl`/`wget`/`fetch`/`powershell` if `IO::Socket::SSL` is absent, external `tar`/`bsdtar`/`7z` fallback for `.tar.xz`/`.tar.zst`/`.7z`, and bundled `Win32::API` on Windows for VT console/UTF-8 support; no CPAN modules like `Data::Dump` in runtime code). It does not assume `cmake`, `git`, `pkg-config`, or even a C compiler is installed. Recipes declare only the tools they actually need and Xeno can bootstrap missing build tools (`cmake`, `ninja`, `zig`, `xrepo`) into its own sandbox.
- **Sandboxed by default:** Xeno never mutates the host OS implicitly. Unqualified package requests reuse compatible existing system installs (when constraints and options allow) or build/install into Xeno's isolated store. System-mutating package managers (`apt::`, `brew::`, `dnf::`, `pacman::`, `apk::`, `zypper::`) only mutate the host when explicitly requested.
- **Lazy resolution:** Rather than treating recipes as standalone auto-executing scripts, Xeno loads recipe definitions purely as metadata inside an isolated evaluation namespace and resolves/builds targets on demand when requested (or when missing headers/libraries/binaries are required).
- **Cross-target aware:** Recipes, lockfiles, and sysroot probes can be evaluated deterministically for foreign OS/architecture targets (e.g., inspecting or locking `linux-arm64` from a Windows host) via an explicit target context (`--abi`, `--plat`, `--arch`) without reading host `$^O` or leaking host binaries or libraries into cross-target lookups.
- **Clean Perl namespace ergonomics:** `use Xeno;` exports nothing in `.pm` modules, `Makefile.PL`, or `.pl` scripts (call `Xeno->install(...)`, `Xeno->xs_args(...)`). When `caller(0)` detects package `main` running in a shell one-liner or stdin (`$file eq '-e' || $file eq '-'`), `Xeno->import` auto-exports `:dsl` (`install`, `resolve`, `xs_args`, `receipt`, `env`) unless explicitly suppressed with `use Xeno ();`.

---

## Target ABI & `abi_key` Model

Xeno explicitly separates the **general host/target ABI** (`Xeno->host_abi`) from **Perl's compiled ABI** (`Xeno->perl_abi`, derived from `%Config`):

- **Canonical `abi_key` format:** `<os>-<arch>-<libc/crt>-<cxx_stdlib>-<linkage>`
  - Examples: `linux-x86_64-gnu-libstdc++-shared`, `windows-x64-msvc-msvc-shared`, `windows-x64-ucrt-libstdc++-shared`, `darwin-arm64-apple-libc++-shared`.
  - Compiler minor/patch versions (e.g., `gcc14` vs. `gcc13`) are stored as informational metadata on the Receipt rather than baked into `abi_key`, so routine compiler point upgrades do not invalidate the local artifact store.
- **XS (`perl_abi`) vs. FFI/CLI (`host_abi`):** On Windows (for example, Strawberry Perl compiled with MinGW/UCRT vs. standalone MSVC builds), `Xeno->xs_args(...)` defaults to `perl_abi` so XS builds never link incompatible ABIs, while CLI commands and standalone FFI default to `host_abi` (overridable via `--abi`, `--plat`, `--arch`).

---

## The Core Primitive: Receipts

Every resolution (satisfied by Xeno's sandbox store, a fresh source/binary build, or a read-only probe of the host OS) produces a **Receipt** (`Xeno::Receipt`).

- **Per-slot `.xeno/receipt.json`:** Stored inside each installed slot using relocatable `${prefix}` path tokens on disk (expanded against the actual store location on `read_file`) so binary caches and stores can be moved cleanly.
- **Transitive closure (`combine`):** `$receipt->combine(@deps)` merges a package with its transitive `requires` closure in dependent-first linker order (`dedup_first` for paths/flags/defines/frameworks, `dedup_last` for `libs`/`static_libs`, and merged `env` with the dependent overriding dependencies).

### Receipt Schema (`.xeno/receipt.json`)

- **Identity & Provenance:**
  - `schema_version`, `name`, `version` (concrete resolved version), `kind` (`library`, `header_only`, `binary`, `toolchain`, `meta`)
  - `source` (`sandbox` | `system`), `provider` (`recipe`, `dist`, `xrepo`, `apt`, `pkgconfig`, `github`, etc.)
  - `abi_key`, `digest`, `recipe_hash`, `commit` (resolved Git SHA when built from VCS)
- **Filesystem Paths:**
  - `prefix`
  - `bin_dirs`, `include_dirs`, `lib_dirs`, `pkgconfig_dirs`, `cmake_prefix_dirs`
- **Compiler & Linker Metadata:**
  - `cflags`, `defines`, `ldflags` (including `-Wl,-rpath` entries for sandboxed POSIX shared libs), `frameworks` (Apple platforms)
  - `libs` (link names, e.g., `SDL3`), `shared_libs` (explicit paths for FFI), `static_libs` (explicit paths)
- **Build Configuration, Graph & Components:**
  - `options` (full resolved key/value map with defaults expanded)
  - `dependencies` (list of resolved dependency digests/identifiers)
  - `env` (environment deltas such as `PATH`, `LD_LIBRARY_PATH`/`DYLD_LIBRARY_PATH`, `PKG_CONFIG_PATH`, `CMAKE_PREFIX_PATH`)
  - `components`, `active_components` (component metadata and active projected slice via `for_components`)

### Consumer Projections & Runtime Shared Library Hygiene

- `xeno info --cflags <spec>` → `include_dirs` + `defines` + `cflags`
- `xeno info --libs <spec>` → `lib_dirs` + `ldflags` + `frameworks` + `libs`
- `xeno info --ffi <spec>` → `shared_libs`
- `xeno info --bin <spec>` → `bin_dirs`
- `xeno info --json <spec>` → serialized `Receipt` / metadata
- **FFI (`Affix`, `FFI::Platypus`)** → `shared_libs` + runtime `env`:
  - **Windows DLLs:** Because Windows has no `rpath`, if `libA.dll` imports `libB.dll` from another store directory, `Xeno->activate_env($receipt)` / `build_env` prepends `bin_dirs` and `lib_dirs` onto `PATH` (or registers DLL search directories) before loading `shared_libs`.
  - **macOS SIP:** Because macOS System Integrity Protection strips `DYLD_LIBRARY_PATH` across system binaries (`/bin/sh`, `/usr/bin/env`, system `perl`), `Xeno::Build` rewrites `.dylib` install names / `@rpath` via `install_name_tool` alongside `-Wl,-rpath` rather than relying solely on `DYLD_LIBRARY_PATH`.
- **XS** → `INC` / `LIBS` with `rpath` or static archive paths (`Xeno->xs_args(...)`, defaulting to `perl_abi`).

---

## Package Kinds & Provider Ecosystems

Xeno separates **what an artifact is** (_kind_) from **where it comes from** (_provider_).

### Supported Package Kinds

- **Compiled libraries (static / shared):** Verified via headers + `.a`/`.lib`/`.dll.a` or `.so`/`.dylib`/`.dll` + ABI compatibility.
- **Header-only libraries:** Verified via headers and `include_dirs` (no compiled binary artifact).
- **CLI binaries / tools:** Verified via executable presence in `bin_dirs` / `PATH` and optional version probe.
- **Toolchains / SDKs / runtimes:** Exposes `bin_dirs` and environment variables (`CC`, `CXX`, sysroots, etc.).
- **Prebuilt binary archives:** Downloaded tarballs/zips verified by SHA-256 and staged without a compiler.
- **Discovery-only probes:** Virtual providers (`pkgconfig::`, `cmake::`, `alien::`, `system::`) that inspect the host/sysroot without installing.

### Provider Ecosystems

**Implemented / Execution Model:**

- **First-party (pure-Perl native):**
  - `recipe` (Xeno's recipe repository & native build system)
  - `dist` (recipes bundled inside the current distribution's `recipes/` or `share/recipes/`)
- **C/C++ & release managers (sandboxed):**
  - **Pure-Perl native:** `github` (direct GitHub Release asset scoring/install & archive/git fetch)
  - **CLI-delegating (invoked directly or auto-bootstrapped into Xeno's store):** `xrepo` (runs `xrepo`/`xmake` directly, with a recipe to bootstrap `xmake`/`xrepo` on demand if missing), `vcpkg`, `conan`, `conda` (`micromamba`/`mamba`), `scoop` (Windows user-space)
- **System OS managers (CLI-delegating, explicit opt-in for host installs):**
  - `apt`, `pacman` (Arch / MSYS2), `brew`, `dnf`/`yum`, `apk`, `zypper`
- **Read-only locators (pure-Perl / non-mutating):**
  - `pkgconfig`, `cmake` (`*Config.cmake` + `--find-package`), `alien` (`Alien::*` CPAN bridge), `system` (`PATH` / `.pc` / file probe)

**Planned / Extensible:**

- `cargo::` (as a provider alongside the `cargo` build driver), `nuget`, `pip`/`uv`, `go`, `npm`/`bun`, `winget`, `pkg` (FreeBSD), `nix`

**Provider adapters:**

- `Xeno::Provider` is the shared adapter contract: every provider receives a store, fetcher, HTTP client, and
  process runner, and returns a standard `Xeno::Receipt` after promoting artifacts into the sandbox store.
- `Xeno::Provider::Github` is a pure-Perl implementation of `github::`: it scores release assets against the target
  ABI, verifies downloads, and supports both archives and bare executables.
- `Xeno::Provider::xrepo` delegates to the `xrepo` CLI and adapts `xrepo fetch --json` output into a Receipt.
- The built-in starter recipe set ships in `recipes/<shard>/` (`cmake`, `curl`, `fmt`, `libpng`, `libsdl3`, `ninja`,
  `openssl`, `sqlite3`, `zlib`) and exercises per-source drivers, GitHub release URLs, `subdir` relocation, and
  conditional build tools.

`Xeno->providers` / `xeno providers` filters providers by the active target/host OS by default (pass `--all` / `all => true` to inspect all registered providers).

---

## Resolution & Sandboxing Policy

### Explicit Provider (`provider::pkg...`, e.g., `apt::somelib`, `xrepo::libsdl3`, `dist::zlib`)

1. **`dist::`** resolves strictly from the extracted/active distribution's bundled `recipes/` (`--dist-dir`, `XENO_DIST_DIR`, CWD, or caller ancestor) and never falls back externally.
2. **`pkgconfig::`, `cmake::`, `alien::`, `system::`** perform read-only discovery (never install/mutate).
3. **`xrepo::`, `vcpkg::`, `conda::`, `conan::`, `scoop::`, `github::`, `apt::`, `brew::`, `pacman::`, `dnf::`, `apk::`, `zypper::`** route directly to that provider.
4. System-mutating installs (`apt::`, `brew::`, `dnf::`, `pacman::`, `apk::`, `zypper::`) are permitted **only** when explicitly named and targeting the host OS.
5. Version constraints are verified before or during installation; if the named provider cannot satisfy the requested version, fail explicitly rather than silently installing an incompatible version.

### Unqualified Spec (`pkg...`, e.g., `libsdl3`, `cmake@>=3.25`)

1. **Check Sandbox Store:** Look up matching concrete versions + `abi_key`/explicit options in Xeno's local store. Return immediately on hit.
2. **Read-Only Host / Sysroot Probe** (skipped when `--no-system` / `XENO_NO_SYSTEM=1` is passed):
   - **Cross-target isolation:** When `target_abi != host_abi`, host OS paths (`PATH`, `/usr`, `/usr/local`, Homebrew, system `.pc` dirs) are **never** probed unless an explicit `--sysroot` is configured (with `PKG_CONFIG_SYSROOT_DIR` scoped strictly inside that sysroot).
   - Inspect the host OS (or configured `sysroot`) without mutating it (pure-Perl `.pc` parsing, `PATH` binary version checks, standard library/header dirs):
     - If _no incompatible non-default build options_ were explicitly requested (or the probe can verify them, such as `.a` presence for `-shared`), and _no version_ is specified or the host version _satisfies_ the constraint (e.g., `>=3.25` matched by `3.30`), synthesize a `system` Receipt and reuse it.
     - Exact pins (e.g., `@3.25.1`), unverifiable custom build options (e.g., `[+wayland,-x11]`, `[cxxstd=20]`), or incompatible host versions fall through to the sandbox.
3. **Sandboxed Build / Install:** Resolve via `recipe` (using Xeno's native build system) or configured non-mutating sandboxed providers (e.g., `xrepo`, `vcpkg`) into Xeno's isolated store.

---

## Spec & Version Grammar (`Xeno::Spec`, `Xeno::Version`, `Xeno::Version::Constraint`)

All CLI arguments, recipe prerequisites, `META.json` `x_xeno` entries, lockfiles, and Perl API calls compile into a single `Xeno::Spec` structure.

### Canonical Syntax

```text
Spec          ::= [ Provider "::" ] PackageName [ "/" ComponentList ] [ "@" VersionExpr ] [ "[" OptionList "]" ]
Provider      ::= [A-Za-z_][A-Za-z0-9_-]*
PackageName   ::= ( "@" [A-Za-z0-9_][A-Za-z0-9._-]*/ )? [A-Za-z0-9_][A-Za-z0-9._+:/-]*
ComponentList ::= ComponentName ( ( "," | "+" ) ComponentName )*
ComponentName ::= [A-Za-z0-9._+-]+
VersionExpr   ::= VersionTerm ( ( "," | "||" ) VersionTerm )*
VersionTerm   ::= [ Comparator ] VersionStr | "#" GitRef | "*" | "x" | "latest"
Comparator    ::= "=" | "!=" | ">=" | "<=" | ">" | "<" | "^" | "~"
OptionList    ::= OptionItem ( "," OptionItem )*
OptionItem    ::= "+" OptionKey | "-" OptionKey | OptionKey "=" ( BareValue | QuotedValue )
```

#### Quick Examples

- `7zip`
- `dist::zlib`
- `github::BurntSushi/ripgrep@^14.0`
- `xrepo::libsdl3@3.2.0`
- `libsdl3@>=3.0, <4.0[+wayland,-x11,cxxstd=20]`
- `curl@~8.10[ssl=openssl,zlib_dir="/opt/custom zlib"]`
- `vcpkg::zlib:x64-linux@1.3.1`
- `boost/filesystem,system@>=1.80`
- `@myorg/my-lib@1.2.3`
- `gtk+@^3.24[+x11]`

### Design Rules for Delimiters & Components

- **`provider::` first:** Splits at the first `::` so downstream identifiers (`vcpkg::zlib:x64-linux`, `github::owner/repo`, `alien::Foo::Bar`) remain intact in `name`.
- **Slashes & Components (`/comp1,comp2`):** Splits `name/comp1,comp2` (or `+` separated) into `components`, **except** when `provider` is `github`, `clib`, `go`, or `conan`, when `name` is `@scope/pkg`, or when the prefix before `/` contains `.` (e.g., `example.com/pkg`). Components can also be appended via `[components="a,b"]`.
- **Components are projection-only:** `/components` select which library/header/define slice is projected via `Receipt->for_components(...)` over a single unified package build; they are **excluded from the store `digest`** so `boost/filesystem` and `boost/regex` share one Boost build without fragmenting the store. Any flag that changes compiled artifacts must be an `[option]`.
- **`@version` before `[options]`:** Prevents `@` inside option values (e.g., `curl[ssl=openssl@3.2]`) from colliding with the package's own version delimiter.
- **Bracketed `[options]`:** Prevents `+` and `-` in package names (`g++`, `gtk+`, `c-ares`) from colliding with feature flags (`+wayland`, `-x11`).

### Version Expressions (`version_expr`)

Designed to cover SemVer _and_ messy C/C++ version schemes (`1.0.2k`, `1.1.1w`, `2024.09.1`, `3.2.0-rc1`, `1.2.13+dfsg`):

| Form                 | Meaning                                                            | Example                  |
| :------------------- | :----------------------------------------------------------------- | :----------------------- |
| `1.2.3` or `=1.2.3`  | Exact match                                                        | `zlib@1.3.1`             |
| `!=1.2.4`            | Exclude version                                                    | `openssl@!=3.0.7`        |
| `>`, `>=`, `<`, `<=` | Inequality bounds                                                  | `cmake@>=3.25`           |
| `^1.2.3`             | Compatible release (`>=1.2.3, <2.0.0`, or `<0.3.0` for `0.2.x`)    | `libsdl3@^3.2`           |
| `~1.2.3`             | Patch-level (`>=1.2.3, <1.3.0`; `~1` caps at `<2.0.0`)             | `curl@~8.10.0`           |
| `1.2.*` / `1.2.x`    | Wildcard range (`>=1.2.0, <1.3.0`)                                 | `libpng@1.6.x`           |
| `*`, `x`, `latest`   | Any non-prerelease version / newest                                | `ninja@latest`           |
| `#<ref>`             | Git tag, branch, or commit SHA (for VCS recipes)                   | `libsdl3@#main`          |
| `expr1, expr2`       | Logical **AND** (commas or whitespace; spaces around `,` optional) | `libsdl3@>=3.0, <4.0`    |
| `expr1 \|\| expr2`   | Logical **OR**                                                     | `openssl@^1.1 \|\| ^3.0` |

_(Prereleases are excluded unless the matching OR-branch explicitly includes a prerelease comparator. For system probing, `Xeno::Version->normalize_distro` strips distro epochs/repack/revision suffixes like `1:2.4.1+dfsg1-2ubuntu1` while preserving `-alpha`/`-beta`/`-rc`/`-pre`/`-dev`.)_

### Option Tokens (`option_list`)

Comma-separated list of option tokens inside brackets (`[ ... ]`):

| Token Form                | Normalized Meaning                                     | Example                                         |
| :------------------------ | :----------------------------------------------------- | :---------------------------------------------- |
| `+feat`                   | Enable boolean / 3-state option (`feat => true`)       | `+wayland`, `+shared`                           |
| `-feat`                   | Disable boolean / 3-state option (`feat => false`)     | `-x11`, `-tests`                                |
| `key=val`                 | Set string/enum/path/dep option (`key => val`)         | `ssl=openssl`, `cxxstd=20`                      |
| `key="val"` / `key='val'` | Quoted value (when value contains spaces, `,`, or `]`) | `cflags="-O2 -DFOO=1"`, `ssl_dir="/opt/my_ssl"` |

### CLI & Perl Ergonomics

Because `[...]` and `<` / `>` trigger globbing and redirection in shells like `zsh` and `bash`:

- **Quoted full spec:**
  ```sh
  xeno install 'libsdl3@>=3.2[+wayland,-x11]'
  ```
- **CLI flag sugar:**
  ```sh
  xeno install libsdl3 -v '>=3.2' --with wayland --without x11 --opt cxxstd=20
  # or:
  xeno install libsdl3 -o +wayland -o -x11 -o cxxstd=20
  ```
- **Perl API overrides:**
  ```perl
  Xeno->install('libsdl3@>=3.2', with => ['wayland'], without => ['x11'], opts => { cxxstd => 20 });
  ```

All three produce the exact same `Xeno::Spec` object.

---

## Recipe DSL: Options, Evaluation & Prerequisites

### Evaluation Isolation (`Xeno::Recipe`)

Each `.pl` recipe executes inside a fresh, disposable package (`Xeno::Recipe::_Eval::<id>`) exposing only declarative DSL verbs (`name`, `option`, `version`, `github`, `requires`, `requires_tool`, `recommends`, `conflicts`, `build`, `test`). Target-conditional rules (`when => ...` or `sub ($ctx) { ... }`) are stored lazily and evaluated strictly against a `Xeno::Target` / `$ctx` object (`$ctx->plat`, `$ctx->arch`, `$ctx->is_cross`, `$ctx->option(...)`)-never `$^O` or `%ENV`-so `Xeno::Resolver->plan` and `xeno lock` never execute `build`/`test` hooks or leak host state.

### Option Declarations

Recipes declare supported flags explicitly so typos fail fast and `xeno info` / `Xeno::UX` can document and render them:

- **`bool`:** Strict `true` / `false` (e.g., `shared`, `tests`, `lto`).
- **`tristate`:** `on` / `off` / `auto` for optional features:
  - `on` (`+feat`) → promotes the optional prerequisite to **required**.
  - `off` (`-feat`) → disables the feature explicitly even if the dependency exists on the host.
  - `auto` (default) → probes whether the dependency is already satisfied (sandbox or host); enables if present, disables cleanly if absent.
- **`enum`:** Fixed set of mutually exclusive values (e.g., `ssl => [qw(openssl mbedtls none)]`).
- **`path`:** Explicit filesystem path to headers/libs/prefix for wiring preinstalled or custom-built software.
- **`string`:** Freeform configuration values (e.g., `cxxstd`, `build_type`).

### Source Declarations & GitHub Sugar

- `version $ver => \%src | \&coderef | \@candidates` - supports static source descriptors, target-aware callbacks (`sub ($ctx) { ... }`), or fallback chains (e.g., prebuilt binary first, source tarball fallback).
- `github 'owner/repo'` + `github_release` / `github_archive` (or `release => ...` / `tag => ...` keys) expand GitHub release/tag archive URLs and default `homepage` and `git_url`.
- `git_url` / `git+https://` / `#ref` clone shallow Git sources (including recursive submodules and commit SHA fallback) via `Xeno::Fetch`.

### Prerequisite Types

- **`requires $spec [, when => ...]`** - Linked/runtime library dependency (resolved for **target ABI**; propagates `include_dirs`, `lib_dirs`, `libs`, `cflags`, `ldflags`, `frameworks` transitively).
- **`requires_tool $spec [, when => ...]`** - Build-time-only executable/toolchain (`cmake`, `ninja`, `nasm`, `protobuf`; resolved for **host ABI**). Prepends `bin_dirs` to build `PATH`; does not leak link flags to downstream consumers.
- **`recommends $spec`** - Soft optional dependency; used/installed if supported on the platform, warns and continues if unavailable.
- **`conflicts $spec`** - Explicitly forbids incompatible dependencies or flag combinations.

### Dependency Graph Unification Rules

- **Keying by `(name, abi_key)`:** DAG and lockfile nodes are keyed by `(name, abi_key)` rather than bare `name`, allowing the same package (e.g., `protobuf`) to coexist as both a host build tool (`requires_tool`) and a target library (`requires`) in a cross-compilation build without conflict.
- **Build tools (`requires_tool`):** Run as isolated subprocesses on the host; multiple versions or variants may coexist side-by-side within a single build graph.
- **Linked libraries (`requires`):** Cannot safely link two differing ABIs/versions of the same library into one target binary. The solver:
  1. Intersects compatible version constraints via `Xeno::Version::Constraint->and`.
  2. Tracks **explicit** vs. **implicit default** options per `Spec`: `Explicit + Default` resolves to the explicit option; matching explicits merge; irreconcilable constraints or conflicting explicit options (`+shared` vs. `-shared`, `<1.3` vs. `>=1.3`) fail loudly with a conflict diagnostic.
  3. **Cycle handling:** Hard `requires` cycles fail explicitly with the full cycle trace (`A -> B -> A`). Cycles crossing a `recommends` or `tristate => 'auto'` edge (such as `freetype` $\leftrightarrow$ `harfbuzz`) automatically break the cycle by resolving the optional back-edge to `off`.

---

## Project Metadata (`META.json` `x_xeno`)

Xeno stays **imperative-first** (`xeno install <spec>`, `Xeno->xs_args(...)`) with no mandatory standalone project manifest file, while supporting optional declarative metadata inside CPAN **`META.json`** via the `CPAN::Meta::Spec` v2 `x_xeno` namespace:

```json
{
  "name": "Alien-SDL3",
  "version": "0.01",
  "meta-spec": {
    "version": 2,
    "url": "https://metacpan.org/pod/CPAN::Meta::Spec"
  },
  "x_xeno": {
    "schema_version": 1,
    "recipes_dir": "recipes",
    "requires": [
      "dist::libsdl3@^3.4[+wayland]",
      {
        "spec": "xrepo::zlib@>=1.2.11",
        "when": { "plat": ["linux", "macosx"] }
      }
    ],
    "requires_tool": ["cmake@>=3.25", "ninja"]
  }
}
```

- Enables `xeno install` / `xeno lock` with no arguments inside a distribution directory, and `Xeno->xs_args_from_meta()` inside `Makefile.PL` (keeping `x_xeno` strictly data-spec strings plus optional declarative `when` maps-while complex Perl logic remains imperative in `Makefile.PL`).

---

## Repository & Sandbox Store Layout

### Remote Recipe Repository (`xeno-recipes`)

Recipes live in a dedicated GitHub repository decoupled from the CPAN release cycle:

- **Sharded layout:** `recipes/<shard>/<pkg>.pl` (e.g., `recipes/7/7zip.pl`, `recipes/l/libsdl3.pl`), where `<shard>` is lowercase `[a-z0-9]` (or `_` for non-alphanumeric prefixes, with optional `lib` shard if needed). Path traversal (`..`, `/`, `\`) is rejected.
- **Registry & sync order:** `Xeno::Repo` keeps a versioned `repos.json` registry under the cache root, supports multiple named repositories (Git URL or raw HTTPS root), and resolves recipes in this order:
  1. Local overrides first: `$ENV{XENO_RECIPES}`, `./recipes` (supports both sharded and flat `<pkg>.pl` for rapid recipe authoring).
  2. Local shallow Git checkouts for every configured repository (`git clone --depth=1` on first use; fast-forwarded via `xeno update` / `xeno repo sync`).
  3. Optional fallback: Raw HTTPS fetch via core `HTTP::Tiny` (`verify_SSL => 1`) when `git` is unavailable, cached per repository.
- **CLI surface:** `xeno search`, `xeno repo list|add|remove|sync`, `xeno update`, and the `add-repo` / `list-repo` / `rm-repo` / `update-repo` aliases operate on the same registry used by resolution.
- **Security note:** Because recipes are executable Perl, top-level recipe code must remain purely declarative (all side effects inside build/test hooks), all remote transfers require verified HTTPS, and users may pin commits or inspect diffs via `git`.

### Sandboxed Artifact Store, Concurrency & Garbage Collection

Installed builds are stored under `$XDG_DATA_HOME/xeno/store/` (or `%LOCALAPPDATA%\xeno\store` on Windows) using a fixed-depth, human-tagged digest layout:

```text
store/
  .locks/
    <digest>.lock                              <-- per-digest flock concurrency guard
  .roots/
    <digest>.json                              <-- explicitly pinned roots
  .work/
    <digest12>/                                <-- short disposable staging/build dir (Windows MAX_PATH safe)
  zlib/
    1.3.1/
      linux-x86_64-gnu-libstdc++-shared-8f3a9c12/
        .xeno/
          receipt.json
        include/
        lib/
      linux-x86_64-gnu-libstdc++-static-19d04e7a/
        .xeno/
          receipt.json
        include/
        lib/
```

- **Concrete version dirs:** Builds always resolve to a concrete exact version (e.g., `1.3.1`), never a range directory.
- **Digest inputs (`SHA-256` over canonicalized JSON):**
  1. Package name, concrete version, and recipe file/source hash
  2. Canonical Target `abi_key` (`os`, `arch`, `libc/crt`, `cxx_stdlib`, `linkage`)
  3. All resolved build-affecting options with defaults expanded and keys sorted
  4. Recursive Merkle digests of all linked dependencies (`requires`)
- **Excluded from digest:** Ephemeral build settings (`-j` concurrency, temporary `work/` paths, mirrors, timestamps) and usage-time `/components` projections.
- **Concurrency & Atomic installation:** Builds acquire `.locks/<digest>.lock` (`flock`), execute inside short `.work/<digest12>/` directories (avoiding Windows 260-char `MAX_PATH` failures during CMake/Ninja builds), pass verification/`on_test` hooks, write `.xeno/receipt.json`, and rename atomically into `store/`.
- **Removal & Garbage Collection (`xeno remove` / `xeno gc`):**
  - Top-level user installs are registered in `.roots/` (transient `requires` and `requires_tool` builds remain unpinned).
  - `xeno remove <spec>` unpins the matching entry from `.roots/` (and accepts `--gc` to sweep newly orphaned slots immediately) without breaking other pinned roots.
  - `xeno gc` performs reachability mark-and-sweep from `.roots/` (plus optional `--keep-latest` or `--lock xeno.lock` roots), removing unreachable slots and stale `.work/` dirs, with `--dry-run` byte accounting.
- **Inspection and transport (`Xeno::Store` + `Xeno::CLI`):**
  - `xeno list [--json]` enumerates installed slots; `xeno scan [--json]` verifies that declared include/lib/bin paths still exist.
  - `xeno info --depgraph [--format plain|dot|json]` renders the resolved requirement graph (including tool edges).
  - `xeno download <spec>` caches a recipe's declared source archive or Git checkout without building.
  - `xeno export <spec> --out <path>` writes a portable slot bundle; `xeno import <bundle>` restores it under a new digest.
  - `xeno clean [--cache|--work|--repos]` removes downloads, raw caches, and stale work directories; `xeno test <spec>` forces a rebuild and runs the recipe `test` hook.

---

## Native Build System, Lockfiles, UX & Bootstrap Stack

- **Core-Perl runtime primitives:**
  - Utilities (`Xeno::Util`): Cross-platform directory management, atomic temp-file writes, canonical JSON serialization (`JSON::PP` with `core_bools`), and list deduplication (`dedup_first` / `dedup_last`).
  - HTTP downloads (`Xeno::Fetch`): `HTTP::Tiny` (with fallback to OS tools `curl`/`wget`/`fetch`/PowerShell if `IO::Socket::SSL` is absent; respects `XENO_OFFLINE`).
  - Checksums: `Digest::SHA` (SHA-256 verification).
  - Archives: `Archive::Tar`, `IO::Zlib`, `IO::Uncompress::Bunzip2`, `IO::Uncompress::Unzip` (with external `tar`/`bsdtar`/`7z` fallback for `.tar.xz`/`.tar.zst`/`.7z`).
  - Git sources: `Xeno::Fetch::checkout_git` (shallow clones, commit SHA fallback, recursive submodules).
  - Discovery & probing: Pure-Perl `.pc` (`pkg-config`) and `*Config.cmake` parsers.
- **Build Drivers (`Xeno::Build`):**
  - `archive` / `binary` (zero-compiler prebuilt installs)
  - `header_only`
  - `cmake`, `meson`, `autotools`, `make`, `cargo`, `zig`, `custom`
  - Drivers automatically inject sandboxed dependency paths (`PATH`, `CMAKE_PREFIX_PATH`, `PKG_CONFIG_PATH`), handle Windows CMake generator/MinGW `.dll.a` import libs, un-nest `DESTDIR` installs, rewrite macOS `.dylib` `@rpath`/`install_name` metadata, and configure POSIX shared library `rpath` metadata.
- **Reproducible Lockfiles (`Xeno::Lockfile`):**
  - Cross-target DAG planning via `Xeno::Resolver->plan` (no builds required).
  - Lockfile schema: `schema_version`, `requests`, `entries` (keyed by `(name, abi_key)` with `recipe_hash`, source URL/checksum, canonical ABI, coerced options, and exact Merkle digests).
  - Multi-target merging (`xeno lock --merge`).
  - Strict verification (`xeno install --locked`, failing on `recipe_hash` tampering unless `--no-strict`).
  - Lock-driven store pruning (`xeno gc --lock xeno.lock`).
- **Interactive TUI & Accessibility (`Xeno::UX`):**
  - Core-only VT/POSIX terminal engine (`POSIX::Termios` on Unix, `Win32::API` VT + CP65001 on Windows) with prompts (`ask_string`, `ask_bool`), selection & dependency-gated toggle trees (`select`, `toggle_tree`), viewport-clamped dependency DAG inspector (`show_deps`), and live concurrent task/log monitor (`task_*`).
  - Honors `NO_COLOR`, `CLICOLOR_FORCE`/`FORCE_COLOR`, `XENO_ASCII` (ASCII glyph fallback), `CI`/`CONTINUOUS_INTEGRATION` (linear append-only log fallback), and panic-safe `$SIG{__DIE__}`/signal restoration.
- **Environment Variables:** `XENO_CACHE`, `XENO_DATA_HOME`, `XENO_OFFLINE`, `XENO_NO_SYSTEM`, `XENO_DIST_DIR`, `XENO_RECIPES`, `XENO_ASCII`, `NO_COLOR`, `CLICOLOR_FORCE`, `FORCE_COLOR`, `CI`.
