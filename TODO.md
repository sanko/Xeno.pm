# Xeno feature port TODO

Tracking the port of missing features from `Exotic.pm` into `Xeno.pm`, preserving
Xeno's `(name, role, abi_key)` node keying, iterative resolver, relocatable store,
provider receipts, and TUI/UX.

Status legend: `[ ]` not started · `[~]` in progress · `[x]` done · `[-]` intentionally skipped

---

## 0. Provider infrastructure (blocking everything else)

- [x] `Xeno::Provider` base class (`find_bin`, `capture`, `run_cmd`, `supported_oses`, `supports_os`)
- [x] Provider registry (`Xeno::_provider_registry`) consumed by `xeno providers`
- [x] `provider_installer` dispatch for `xrepo::` and `github::`
- [x] Probe path for `pkgconfig:: cmake:: alien:: system::` (`Xeno::Probe`)
- [x] Shared staged-install helper on `Xeno::Provider` (digest → work → promote → receipt)
- [x] Shared `System` base for distro package managers (sudo prefix, version normalization, install skeleton)
- [ ] Expand registry + `Xeno::Resolver` provider sets so every ported name is recognized
- [ ] Provider `install()` contract: system managers return `source => system` receipts;
      sandbox toolchains stage into the store and return promoted `source => sandbox` receipts
- [ ] `xeno providers` shows availability (`available`) and kind
- [ ] Documentation in `lib/Xeno/Provider.pod` and `docs/spec.md`

---

## 1. System package-manager providers (native, mutating)

These run the host package manager, are host-only (`supports_cross => false`), and
return `source => system` receipts. No store staging.

| provider | os                     | status | notes |
|----------|------------------------|--------|-------|
| apt      | linux/android          | [ ]    | `apt-cache show` / `apt-get install` |
| brew     | macosx/linux           | [ ]    | `brew info --json=v2`, `brew search` |
| dnf      | linux                  | [ ]    | `dnf`/`yum` fallback, version-release |
| yum      | linux                  | [ ]    | thin `dnf` alias |
| pacman   | linux/windows (MSYS2)  | [ ]    | `pacman -Q` then `-Si` |
| apk      | linux                  | [ ]    | `apk info -W` / `search -a` |
| zypper   | linux                  | [ ]    | `zypper info` |
| pkg      | freebsd/dragonfly      | [ ]    | `pkg rquery`/`info`, PORTEPOCH/PORTREVISION |
| winget   | windows                | [ ]    | `winget show`, `install --silent` |
| nix      | linux/darwin           | [ ]    | `nix search --json`, `nix build --print-out-paths` |
| scoop    | windows                | [ ]    | local install under `~/scoop`, no admin |

Tests: `t/203_xeno_providers_system.t` (fake `cmd_runner`, no real package manager).

---

## 2. Language / package toolchain providers (sandboxed, staged)

These mutate an isolated stage, then promote into the Xeno store via the shared
staged-install helper, returning `source => sandbox` receipts.

| provider | backend            | status | notes |
|----------|--------------------|--------|-------|
| cargo    | crates.io          | [ ]    | `cargo install --root`, rust triple for cross |
| go       | Go modules         | [ ]    | `go install module@tag`, GOBIN/GOOS/GOARCH |
| npm      | npm / bun          | [ ]    | `npm install --prefix`, `bun add --cwd` |
| pip      | PyPI + uv/python   | [ ]    | venv/pip or `uv pip`, Scripts vs bin |
| uv       | PyPI + uv/python   | [ ]    | alias of pip semantics |
| nuget    | NuGet v3 flatcontainer | [ ] | pure-Perl zip extract, RID native libs |
| conan    | Conan 1/2          | [ ]    | `conan install -g PkgConfigDeps` |
| conda    | conda-forge        | [ ]    | micromamba/mamba/conda, Library/ layout |
| vcpkg    | vcpkg              | [ ]    | triplet-aware install |

Tests: `t/204_xeno_providers_sandbox.t` (fake runners create staged files; verify promotion).

---

## 3. Probe providers (read-only discovery)

Already provided by `Xeno::Probe`; verify parity with Exotic's richer variants.

- [x] `pkgconfig::`
- [x] `cmake::` (pure-Perl `*Config.cmake` scan + optional `cmake --find-package`)
- [x] `alien::` (Alien::Base introspection)
- [x] `system::` (pkg-config / headers / libs heuristics)
- [ ] `CmakeFind` parity audit: sysroot prefixes, GNU multiarch dirs, `ConfigVersion.cmake`
- [ ] `Alien` parity audit: local `@INC` scan + MetaCPAN search, static cflags/libs
- [ ] `alien::` search surfaced through `xeno search --provider alien`

---

## 4. Tools

Exotic's `Exotic::Tool::*` are largely stubs. Port only what Xeno really needs, but
track the intent.

- [ ] `Xeno::Tool::Make` (jobs, verbose, config vars, install)
- [ ] `Xeno::Tool::Cmake` (generator, build dir, install prefix, cross toolchain)
- [ ] Map `Xeno::Build` driver hooks onto the tool classes (avoid duplicate logic)
- [ ] `Cmake::Find` / `Make` round-trip tests

---

## 5. Resolver & provider wiring

- [ ] Extend `%SYSTEM_MUTATING_PROVS` with `pkg nix winget` (as appropriate)
- [ ] Extend `%EXTERNAL_PROVS` to cover every staged provider (`conan conda vcpkg cargo go npm bun pip uv nuget github scoop`)
- [ ] Keep `probe` providers out of `provider_installer`
- [ ] Reject system-mutating providers for cross targets with a clear message
- [ ] Surface provider availability in plan warnings (e.g. missing `vcpkg`)

---

## 6. Tests

- [x] `t/201_xeno_provider_xrepo.t`
- [x] `t/202_xeno_provider_github.t`
- [ ] `t/203_xeno_providers_system.t`
- [ ] `t/204_xeno_providers_sandbox.t`
- [ ] `t/205_xeno_providers_dispatch.t` (`Xeno->install('apt::...')` etc. with fakes)
- [ ] Cross-provider search aggregation test
- [ ] Keep full suite green (`prove -l t`)

---

## 7. Recipe & build parity (xmake-repo porting)

- [x] xmake-style `patch`/`patches` arguments: `(version, patch, sha256, patch2, sha2562, ...)` and ranges
- [x] Local patch paths relative to recipe/package dir, globs, directories, and archive bundles
- [x] URL patches with sha256 verification, `reverse`, per-patch `strip`/`subdir`, `when`
- [x] Apply patches relative to effective source/subdir target
- [x] Include patch identities/options in effective recipe hash so patch edits invalidate cached builds
- [x] Automatic build-system detection (`cmake`, `meson`, `autotools`, `make`, `cargo`, `zig`) when no driver is declared
- [ ] Audit xmake-repo edge cases: `add_patchfiles`/`add_patchdirs`, patch list table forms
- [ ] Port prerequisite/action parity gaps discovered while porting packages

---

## 8. Docs / packaging

- [ ] `lib/Xeno/Provider.pod`: base contract + list of providers
- [ ] Per-provider pods (`lib/Xeno/Provider/*.pod`)
- [ ] `README.md` provider matrix
- [ ] `docs/spec.md` provider section
- [ ] `MANIFEST` for every new module/test/pod
- [ ] `Changes.md` entries

---

## Working notes

- Reference implementation: `E:\Merge\Exotic.pm` (`lib/Exotic/Provider/*.pm`).
- Xeno's base `Xeno::Provider` already provides `store`, `fetch`, `http_client`,
  `find_bin`, `capture`, `run_cmd`, `supported_oses`, `supports_os`.
- `Xeno::Store`: `compute_digest` → `prepare_work` → `promote(stage, receipt)`.
  `promote` writes a relocatable receipt and atomically renames the stage.
- `Xeno::Receipt` accepts `bin_dirs include_dirs lib_dirs pkgconfig_dirs
  cmake_prefix_dirs cflags defines ldflags frameworks libs shared_libs static_libs
  env options`.
- `Xeno::Version->normalize_distro($raw)` strips epochs/revisions for distro strings.
- `Xeno::ABI`: `os arch libc linkage`, `abi_key($kind)`, `is_windows`, `is_cross`,
  `xrepo_plat`, `xrepo_arch`, `vcpkg_triplet`.
- System providers must not be used for cross builds; the resolver already guards this.
- Tests must avoid real package managers: inject `cmd_runner` /
  `capture_run`-style callables and use temp stores.
