# Xeno.pm

Before I repeat bad ideas from my first attempt, let me set out with a plan.

---

## Overview & Goals

**Xeno** is a cross-ecosystem package resolver, sandboxed build system, and artifact metadata engine written in modern Perl (`v5.40+`). It serves four primary consumers from a single unified resolution model:

1. **CLI:** `xeno install cmake`, `xeno info --cflags libsdl3`, `xeno info --depgraph libsdl3`, `xeno info --json ninja`, `xeno fetch --libs fmt`, `xeno install xrepo::libsdl3`, `xeno search zlib`, `xeno list -v`, `xeno scan`, `xeno repo add`, `xeno export`/`import`, `xeno exec ninja -- --version`, `xeno env libsdl3`
2. **FFI** (`Affix`, `FFI::Platypus`, etc.): Direct resolution of shared library paths (`.so`, `.dylib`, `.dll`) and runtime library dependencies (`Xeno->activate_env($receipt)`).
3. **XS** (`ExtUtils::MakeMaker`, `Module::Build`): Compiler flags, include paths, link flags (including `rpath`), static/shared archives, and build tools matching Perl's compiled ABI (`Xeno->xs_args(...)`, `Xeno->xs_args_from_meta(...)`).
4. **One-liners & scripts:** `perl -MXeno -e 'install "ninja"'`

### Initial Goals

- **Zero-prerequisite bootstrap:** Out of the box, Xeno requires only Perl `v5.40` core (with OS fallback via `curl`/`wget`/`fetch`/`powershell` if `IO::Socket::SSL` is absent, external `tar`/`bsdtar`/`7z` fallback for `.tar.xz`/`.tar.zst`/`.7z`, and bundled `Win32::API` on Windows for VT console/UTF-8 support; no CPAN modules like `Data::Dump` in runtime code). It does not assume `cmake`, `git`, `pkg-config`, or even a C compiler is installed. Recipes declare only the tools they actually need and Xeno can bootstrap missing build tools (`cmake`, `ninja`, `zig`, `xrepo`) into its own sandbox.
- **Sandboxed by default:** Xeno never mutates the host OS implicitly. Unqualified package requests reuse compatible existing system installs (when constraints and options allow) or build/install into Xeno's isolated store. System-mutating package managers (`apt::`, `brew::`, `dnf::`, `yum::`, `pacman::`, `apk::`, `zypper::`, `winget::`, `pkg::`) only mutate the host when explicitly requested.
- **Lazy resolution:** Rather than treating recipes as standalone auto-executing scripts, Xeno loads recipe definitions purely as metadata inside an isolated evaluation namespace and resolves/builds targets on demand when requested (or when missing headers/libraries/binaries are required).
- **Cross-target aware:** Recipes, lockfiles, and sysroot probes can be evaluated deterministically for foreign OS/architecture targets (e.g., inspecting or locking `linux-a64` from a Windows host) via an explicit target context (`--abi`, `-t/--target`, `-p/--plat`, `-a/--arch`, `-k/--kind`) without reading host `$^O` or leaking host binaries or libraries into cross-target lookups.
- **Clean Perl namespace ergonomics:** `use Xeno;` exports nothing in `.pm` modules, `Makefile.PL`, or `.pl` scripts (call `Xeno->install(...)`, `Xeno->xs_args(...)`). When `caller(0)` detects package `main` running in a shell one-liner or stdin (`$file eq '-e' || $file eq '-'`), `Xeno->import` auto-exports `:dsl` (`install`, `resolve`, `receipt`, `xs_args`, `xs_args_from_meta`, `env`, `activate_env`) unless explicitly suppressed with `use Xeno ();`.

---

## Target ABI & `abi_key` Model

Xeno explicitly separates the **general host/target ABI** (`Xeno::ABI->host_abi`) from **Perl's compiled ABI** (`Xeno::ABI->perl_abi`, derived from `%Config`):

- **Canonical `abi_key` format:**
  - Libraries: `<os>-<arch>-<libc/crt>-<cxx_stdlib>-<linkage>` (e.g., `linux-x64-gnu-libstdcxx-shared`, `windows-x64-msvc-msvc-shared`, `windows-x64-ucrt-libstdcxx-shared`, `macosx-a64-apple-libcxx-shared`)
  - Binaries & toolchains: `<os>-<arch>-<libc>`
  - Header-only & meta packages: `noarch`
  - Compiler minor/patch versions (e.g., `gcc14` vs. `gcc13`) are stored as informational metadata rather than baked into `abi_key`, so routine compiler point upgrades do not invalidate the local artifact store.
- **XS (`perl_abi`) vs. FFI/CLI (`host_abi`):** On Windows (for example, Strawberry Perl compiled with MinGW/UCRT vs. standalone MSVC builds), `Xeno->xs_args(...)` defaults to `perl_abi` so XS builds never link incompatible ABIs, while CLI commands and standalone FFI default to `host_abi` (overridable via `--abi`, `-t/--target`, `-p/--plat`, `-a/--arch`, `XENO_ABI`).

---

## The Core Primitive: Receipts

Every resolution (satisfied by Xeno's sandbox store, a fresh source/binary build, an external provider, or a read-only probe of the host OS) produces a **Receipt** (`Xeno::Receipt`).

- **Per-slot `.xeno/receipt.json`:** Stored inside each installed slot using relocatable `${prefix}` path tokens on disk (expanded against the actual store location on `load_receipt`) so binary caches and exported slots can be moved across machines cleanly.
- **Transitive closure (`combine`):** `$receipt->combine(@deps)` merges a package with its transitive public `requires` closure in dependent-first linker order (`dedup_first` for paths/flags/defines/frameworks, `dedup_last` for `libs`/`static_libs`, and merged `env` with the dependent overriding dependencies). Dependencies marked `private => 1` are excluded from downstream consumer closures.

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

- `xeno info <spec>` → read-only metadata, recipe schema, options, and install status (never triggers a build)
- `xeno info --cflags|--ldflags|--libs|--ffi|--bin|--prefix <spec>` → reads flags/paths for an already-installed package
- `xeno fetch [--external] [--cflags] [--ldflags] [--libs] [--json] <spec>` → ensures the package is resolved and prints compiler/linker flags or JSON metadata
- **FFI (`Affix`, `FFI::Platypus`)** → `shared_libs` + runtime `env`:
  - **Windows DLLs:** Because Windows has no `rpath`, if `libA.dll` imports `libB.dll` from another store directory, `Xeno->activate_env($receipt)` / `build_env` prepends `bin_dirs` and `lib_dirs` onto `PATH` before loading `shared_libs`.
  - **macOS SIP:** Because macOS System Integrity Protection strips `DYLD_LIBRARY_PATH` across system binaries (`/bin/sh`, `/usr/bin/env`, system `perl`), `Xeno::Build` rewrites `.dylib` install names to `@rpath/<name>` via `install_name_tool` alongside `-Wl,-rpath` rather than relying solely on `DYLD_LIBRARY_PATH`.
- **XS** → `INC` / `LIBS` with `rpath` or static archive paths (`Xeno->xs_args(...)`, `Xeno->xs_args_from_meta(...)`, defaulting to `perl_abi`).

---

## Package Kinds & Provider Ecosystems

Xeno separates **what an artifact is** (_kind_) from **where it comes from** (_provider_).

### Supported Package Kinds

- **Compiled libraries (static / shared):** Verified via headers + `.a`/`.lib`/`.dll.a` or `.so`/`.dylib`/`.dll` + ABI compatibility.
- **Header-only libraries:** Verified via headers and `include_dirs` (no compiled binary artifact).
- **CLI binaries / tools:** Verified via executable presence in `bin_dirs` / `PATH` and optional version probe.
- **Toolchains / SDKs / runtimes:** Exposes `bin_dirs` and environment variables.
- **Prebuilt binary archives:** Downloaded tarballs/zips verified by SHA-256 and staged without a compiler.
- **Discovery-only probes:** Virtual providers (`pkgconfig::`, `cmake::`, `alien::`, `system::`) that inspect the host/sysroot without installing.

### Provider Ecosystems

- **First-party (pure-Perl native):**
  - `recipe` (Xeno's recipe repository & native build system)
  - `dist` (recipes bundled inside the current distribution's `xenofiles/` or `share/xenofilexenofiles/`)
- **C/C++ & release managers (sandboxed):**
  - **Pure-Perl native:** `github` (GitHub Release asset scoring/install & archive/git fetch), `nuget` (NuGet v3 flatcontainer + pure-Perl zip extraction)
  - **CLI-delegating:** `xrepo` (invokes `xrepo`/`xmake` and adapts `xrepo fetch --json`), `vcpkg` (triplet-aware), `conan` (Conan 1/2 + `PkgConfigDeps`), `conda` (`micromamba`/`mamba`/`conda`), `scoop` (Windows user-space), `nix` (`/nix/store` isolation)
- **Language ecosystem managers (sandboxed, staged into store):**
  - `cargo` (crates.io, cross-target aware), `go` (Go modules via `GOBIN`/`GOOS`/`GOARCH`), `uv`/`pip` (PyPI JSON + `uv` or `python -m venv`), `npm`/`bun` (npm registry + isolated prefix)
- **System OS managers (CLI-delegating, explicit opt-in for host-only mutating installs):**
  - `apt` (Debian/Ubuntu/Termux), `pacman` (Arch / MSYS2), `brew` (macOS / Linuxbrew), `dnf` / `yum` (Fedora/RHEL), `apk` (Alpine), `zypper` (openSUSE), `winget` (Windows), `pkg` (FreeBSD/DragonFly)
- **Read-only locators (pure-Perl / non-mutating):**
  - `pkgconfig` (pure-Perl `.pc` parser with `requires`/`requires.private` closure), `cmake` (`*Config.cmake` / `ConfigVersion.cmake` scanner), `alien` (`Alien::*` `@INC` introspection + MetaCPAN search), `system` (`PATH` / header / library file probe)

**Provider adapters:**

- `Xeno::Provider` is the shared adapter contract: every provider receives `store`, `fetch`, `http_client`, and `cmd_runner`, exposes `id`, `available`, `supported_oses`, `supports_os`, `is_system_mutating`, `supports_cross`, `info`, `search`, and `install`, and provides `install_staged` to promote sandboxed builds into `Xeno::Store`.
- `Xeno::Provider::System` provides the shared host-OS package manager base (`sudo` prefixing, distro version normalization, `info`/`install` skeleton) for `Apt`, `Brew`, `Dnf`, `Yum`, `Pacman`, `Apk`, `Zypper`, `Pkg`, `Winget`, and `Nix`.
- `Xeno::Provider::Github` scores release assets against the target `Xeno::ABI` and stages archives or bare executables into the store.
- The built-in starter recipe set ships in `recipes/<shard>/` (`cmake`, `curl`, `fmt`, `libpng`, `libsdl3`, `ninja`, `openssl`, `sqlite3`, `zlib`).

`Xeno->providers` / `xeno providers` filters providers by the active target/host OS and reports availability, sandboxing, and cross-support (pass `--all` to list all registered providers including unsupported OSes, or `-t <triple>` / `--json`).

---

## Resolution & Sandboxing Policy

### Explicit Provider (`provider::pkg...`, e.g., `apt::somelib`, `xrepo::libsdl3`, `dist::zlib`)

1. **`dist::`** resolves strictly from the extracted/active distribution's bundled `recipes/` (`--dist-dir`, `XENO_DIST_DIR`, CWD, or caller ancestor) and never falls back externally.
2. **`pkgconfig::`, `cmake::`, `alien::`, `system::`** perform read-only discovery (never install/mutate).
3. **`xrepo::`, `vcpkg::`, `conda::`, `conan::`, `scoop::`, `github::`, `cargo::`, `go::`, `uv::`/`pip::`, `npm::`/`bun::`, `nuget::`, `nix::`, `apt::`, `brew::`, `pacman::`, `dnf::`, `yum::`, `apk::`, `zypper::`, `winget::`, `pkg::`** route directly to that provider.
4. System-mutating installs (`apt::`, `brew::`, `dnf::`, `yum::`, `pacman::`, `apk::`, `zypper::`, `winget::`, `pkg::`) are permitted **only** when explicitly named and targeting the host OS.
5. Version constraints are verified before or during installation; if the named provider cannot satisfy the requested version, fail explicitly rather than silently installing an incompatible version.

### Unqualified Spec (`pkg...`, e.g., `libsdl3`, `cmake@>=3.25`)

1. **Check Sandbox Store:** Look up matching concrete versions + `abi_key`/explicit options in Xeno's local store. Return immediately on hit.
2. **Read-Only Host / Sysroot Probe** (skipped when `--no-system` / `XENO_NO_SYSTEM=1` is passed):
   - **Cross-target isolation:** When `target_abi != host_abi`, host OS paths (`PATH`, `/usr`, `/usr/local`, Homebrew, system `.pc` dirs) are **never** probed unless an explicit `--sysroot` is configured (with paths scoped strictly inside that sysroot).
   - Inspect the host OS (or configured `sysroot`) and any recipe-declared read-only `extsources` (`pkgconfig::`, `cmake::`, `alien::`, `system::`) without mutating it:
     - If _no incompatible non-default build options_ were explicitly requested (or the probe can verify them, such as `.a` presence for static linkage), and _no version_ is specified or the host version _satisfies_ the constraint (e.g., `>=3.16` matched by `3.29.2`), synthesize a `system` Receipt and reuse it.
     - Exact pins (e.g., `@3.25.1`), unverifiable custom build options (e.g., `[+wayland,-x11]`, `[cxxstd=20]`), or incompatible host versions fall through to the sandbox.
3. **Sandboxed Build / Install:** Resolve via `recipe` (using Xeno's native build system) or configured non-mutating fallback providers (e.g., `xrepo`) into Xeno's isolated store.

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

### Version Expressions & Option Tokens

- Comparators: `=`, `!=`, `>`, `>=`, `<`, `<=`, `^` (compatible), `~` (patch-level), `1.2.*`/`1.2.x`, `*`/`x`/`latest`, `#<git_ref>`, `,` (AND), `||` (OR).
- Prereleases are excluded unless the matching OR-branch explicitly includes a prerelease comparator. `Xeno::Version->normalize_distro` strips distro epochs/repack/revision suffixes (`1:2.4.1+dfsg1-2ubuntu1`) while preserving `-alpha`/`-beta`/`-rc`/`-pre`/`-dev`.
- Options: `+feat`, `-feat`, `key=val`, `key="quoted val"`.
- CLI sugar: `-t/--target`, `-p/--plat`, `-a/--arch`, `-m/--mode`, `-k/--kind`, `-f/--configs`, `-v/--version`, `--with`, `--without`, `-o/--opt`, `--sysroot`, `--force`, `--skip-test`, `--json`.

---

## Recipe DSL: Options, Evaluation & Prerequisites

### Evaluation Isolation (`Xeno::Recipe`)

Each `.pl` recipe executes inside a fresh, disposable package (`Xeno::Recipe::_Eval::R<seq>`) exposing declarative DSL verbs (`name`, `description`, `homepage`, `license`, `kind`, `driver`, `github`, `git_url`, `github_release`, `github_archive`, `urls`, `option`, `version`, `extsources`, `patch`/`patches`, `component`/`components`, `default_components`, `cmake_args`, `syslinks`, `frameworks`, `requires`, `requires_tool`, `recommends`, `conflicts`, `on_load`, `on_prepare`, `on_configure`, `build`/`on_install`, `test`/`on_test`). Target-conditional rules (`when => ...` or `sub ($ctx) { ... }`) are evaluated strictly against a `Xeno::Recipe::Context` (`$ctx->plat`, `$ctx->arch`, `$ctx->is_cross`, `$ctx->is_subhost`, `$ctx->option(...)`)—never `$^O` or `%ENV`—so `Xeno::Resolver->plan`, `info`, and `xeno lock` never execute `build`/`test` hooks or leak host state.

### Option Declarations

- **`bool`:** Strict `true` / `false` (e.g., `shared`, `tests`).
- **`tristate`:** `on` / `off` / `auto` for optional features (`on` promotes to required, `off` disables explicitly, `auto` probes satisfied dependencies via `_evaluate_recipe_auto` before expanding edges).
- **`enum`**, **`path`**, **`string`**: Validated typed options.

### Sources, Patches & Extsources

- `version $ver => \%src | \&coderef | \@candidates` and `version '<alias>:<ver>' => ...` with `urls( archive => [...], github => ... )` support template expansion (`$(version)`, `$(ver)`), multi-mirror arrays, and automatic fallback chains.
- `extsources $spec [, when => ...]` declares native/system package manager aliases (`apt::libssl-dev`, `pacman::openssl`, `brew::openssl@3`); read-only extsources (`pkgconfig::`, `cmake::`, `alien::`, `system::`) are probed before building from source.
- `patch` / `patches` accepts version constraints (`'*'`, `'<=1.2.3'`), local files/globs/directories/archives relative to the recipe directory, inline diff text (`content`), or remote URLs with SHA-256 verification, plus `strip`, `subdir`, `reverse`, and `when`. Effective patch identities are folded into `recipe_hash` so patch edits invalidate cached store slots automatically.

### Prerequisite Types & Graph Unification

- **`requires $spec [, private => 1, when => ...]`** - Target library dependency (resolved for **target ABI**). `private => 1` deps are built and linked for the package itself without leaking into downstream consumers.
- **`requires_tool $spec [, when => ...]`** - Host build tool (resolved for **host ABI**).
- **`recommends $spec`** - Soft optional dependency; breaks optional cycles (`freetype` ↔ `harfbuzz`) and skips gracefully if unavailable.
- **`conflicts $spec`** - Forbids incompatible dependencies or version ranges (ignoring target-vs-tool role pairs).
- **Keying by `(name, role, abi_key)`:** DAG nodes are keyed by `(name, role, abi_key)` so the same package (e.g., `nasm` or `protobuf`) can coexist cleanly as both a host tool and a target artifact. Iterative fixed-point solving + conflict-directed backtracking (`_solve_plan`) converges options and version intersections before bottom-up Merkle digesting.

---

## Project Metadata (`META.json` `x_xeno`)

Xeno stays **imperative-first** (`xeno install <spec>`, `Xeno->xs_args(...)`) while supporting optional declarative metadata inside CPAN **`META.json`** via `x_xeno` (`schema_version`, `recipes_dir`, `requires`, `requires_tool`, conditional `when` maps). This enables zero-argument `xeno install` / `xeno lock` and `Xeno->xs_args_from_meta()`.

---

## Repository & Sandbox Store Layout

### Remote Recipe Repository (`Xeno::Repo`)

- **Sharded layout:** `recipes/<shard>/<pkg>.pl` (`[a-z0-9]` or `_`). Path traversal is rejected.
- **Multi-repo registry (`repos.json`):** Supports named Git or raw HTTPS repositories via `xeno repo list|add|remove|sync`, `xeno update`, and top-level aliases (`add-repo`, `list-repo`, `rm-repo`, `update-repo`).
- **Resolution order:** Local overrides (`$ENV{XENO_FILES}`, `./xenofilexenofiles`) → synced Git repo checkouts (`git clone --depth=1`) → optional raw HTTPS fetch via `HTTP::Tiny` when `git` is absent.
- **Non-evaluating search:** `xeno search` / `Xeno::Repo->search_details` supports wildcard/regex queries across local recipes, synced repos, and external providers (`provider::query` or `--all`).

### Sandboxed Artifact Store (`Xeno::Store`)

Installed builds live under `$XENO_DATA_HOME/xeno/store/` (or `%LOCALAPPDATA%\xeno\store` on Windows):

```text
store/
  .locks/<digest>.lock
  .roots/<digest>.json
  .work/<digest12>/
  <name>/<version>/<abi_key>-<digest8>/
    .xeno/receipt.json
    include/ lib/ bin/
```

- **Digest inputs:** Canonical SHA-256 over `schema`, `name`, concrete `version`, `kind`, effective `recipe_hash` (including patches), `abi_key`, all resolved build options, and sorted target dependency Merkle digests.
- **Concurrency & Atomic promotion:** Per-digest `flock`, short `.work/<digest12>/` staging (Windows `MAX_PATH` safe), relocatable `${prefix}` rewriting in `.xeno/receipt.json`, and atomic rename into `store/`.
- **Lifecycle & transport (`Xeno::Store` + `Xeno::CLI`):**
  - `xeno remove [-y] [--all] [--no-gc] <spec>` unpins roots and sweeps unreferenced slots via `gc` (unless `--no-gc`).
  - `xeno gc [--dry-run] [--work] [--keep-latest] [--keep-roots] [--lock <file>] [--json]` runs mark-and-sweep from `.roots/`.
  - `xeno list [-v] [--json]` and `xeno scan [--json]` inspect installed slots and verify on-disk directory integrity.
  - `xeno download [-o <dir>] <spec>` caches declared source archives or git checkouts without building.
  - `xeno export [-o <dest.tar.gz>] <spec>` and `xeno import [-i <bundle.tar.gz>] [--force] [--no-pin]` archive and relocate store slots cleanly.
  - `xeno clean [--cache]` purges download/repo caches or delegates to `gc`.
  - `xeno test <spec>` forces a rebuild and executes the recipe's verification `test` hook.

---

## Native Build System, Lockfiles, UX & Bootstrap Stack

- **Core-Perl runtime primitives:** `Xeno::Util`, `Xeno::Fetch`, `Xeno::Patch` (pure-Perl unified diff parser/applier with path-traversal guards, fuzz matching, and `-R`/reverse support), `Xeno::Probe`.
- **Build Drivers (`Xeno::Build` & `Xeno::Build::Context`):**
  - `archive` / `binary`, `header_only`, `cmake`, `meson`, `autotools`, `make`, `cargo`, `zig`, `custom`, plus automatic build-system detection (`detect_driver`) when no driver is declared.
  - Compiler smoke tests via `$ctx->check_csnippets` / `$ctx->check_cxxsnippets` (`ExtUtils::CBuilder`).
- **Reproducible Lockfiles (`Xeno::Lockfile`):**
  - Cross-target planning, `(role:abi_key:name)` entries, `xeno lock --merge`, strict `recipe_hash` verification (`xeno install --locked --lock <file>`, `--no-strict` override), and `xeno gc --lock <file>`.
- **Interactive TUI & Accessibility (`Xeno::UX`):**
  - Core-only VT/POSIX terminal engine (`POSIX::Termios` on Unix, `Win32::API` VT + CP65001 on Windows) with prompts (`ask_string`, `ask_bool`), selection & dependency-gated toggle trees (`select`, `toggle_tree`), viewport-clamped dependency DAG inspector (`show_deps`), and live concurrent task/log monitor (`task_*`).
  - Honors `NO_COLOR`, `FORCE_COLOR`, `TERM=dumb`, non-UTF-8 locale ASCII fallback, `CI`/`CONTINUOUS_INTEGRATION`, and panic-safe `$SIG{__DIE__}` / signal restoration.
- **Environment Variables:** `XENO_CACHE`, `XENO_DATA_HOME`, `XENO_ABI`, `XENO_OFFLINE`, `XENO_NO_SYSTEM`, `XENO_DIST_DIR`, `XENO_RECIPES`, `XENO_REPO_URL`, `XENO_REPO_BRANCH`, `XENO_REPO_REV`, `XENO_RAW_URL`, `XENO_JOBS`, `NO_COLOR`, `FORCE_COLOR`, `CI`.
