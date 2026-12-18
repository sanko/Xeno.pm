# Xeno feature port TODO

Tracking the port of missing features from `Exotic.pm` into `Xeno.pm`, preserving
Xeno's `(name, role, abi_key)` node keying, iterative resolver, relocatable store,
provider receipts, and TUI/UX.

Status legend: `[ ]` not started · `[~]` in progress · `[x]` done · `[-]` intentionally skipped

---

## 0. Provider infrastructure

- [x] `Xeno::Provider` base class (`find_bin`, `capture`, `run_cmd`, `supported_oses`, `supports_os`)
- [x] Provider registry (`Xeno::_provider_registry`) consumed by `xeno providers`
- [x] `provider_installer` dispatch for all registered providers
- [x] Probe path for `pkgconfig:: cmake:: alien:: system::` (`Xeno::Probe`)
- [x] Shared staged-install helper on `Xeno::Provider` (`install_staged`: digest → work → promote → receipt)
- [x] Shared `System` base for distro package managers (sudo prefix, version normalization, install skeleton)
- [x] Expand registry + `Xeno::Resolver` provider sets so every ported name is recognized
- [x] Provider `install()` contract: system managers return `source => system` receipts;
      sandbox toolchains stage into the store and return promoted `source => sandbox` receipts
- [x] `xeno providers` shows availability (`available` / `unavailable` / `unsupported-os`) and flags
- [x] Documentation in `lib/Xeno/Provider.pod` and `docs/spec.md`

---

## 1. System package-manager providers (native, mutating)

| provider | os                    | status | notes                                              |
| -------- | --------------------- | ------ | -------------------------------------------------- |
| apt      | linux/android         | [x]    | `apt-cache show` / `apt-get install`               |
| brew     | macosx/linux          | [x]    | `brew info --json=v2`, `brew search`               |
| dnf      | linux                 | [x]    | `dnf`/`yum` fallback, version-release              |
| yum      | linux                 | [x]    | thin `dnf` alias                                   |
| pacman   | linux/windows (MSYS2) | [x]    | `pacman -Q` then `-Si`                             |
| apk      | linux                 | [x]    | `apk info -W` / `search -a`                        |
| zypper   | linux                 | [x]    | `zypper info`                                      |
| pkg      | freebsd/dragonfly     | [x]    | `pkg rquery`/`info`, PORTEPOCH/PORTREVISION        |
| winget   | windows               | [x]    | `winget show`, `install --silent`                  |
| nix      | linux/macosx          | [x]    | `nix search --json`, `nix build --print-out-paths` |
| scoop    | windows               | [x]    | local install under `~/scoop`, no admin            |

Tests: `t/203_xeno_providers_system.t` (mocked `cmd_runner`, all passing).

---

## 2. Language / package toolchain providers (sandboxed, staged)

| provider | backend                | status | notes                                         |
| -------- | ---------------------- | ------ | --------------------------------------------- |
| cargo    | crates.io              | [x]    | `cargo install --root`, rust triple for cross |
| go       | Go modules             | [x]    | `go install module@tag`, GOBIN/GOOS/GOARCH    |
| npm      | npm / bun              | [x]    | `npm install --prefix`, `bun add --cwd`       |
| pip      | PyPI + uv/python       | [x]    | venv/pip or `uv pip`, Scripts vs bin          |
| uv       | PyPI + uv/python       | [x]    | alias of pip semantics                        |
| nuget    | NuGet v3 flatcontainer | [x]    | pure-Perl zip extract, RID native libs        |
| conan    | Conan 1/2              | [x]    | `conan install -g PkgConfigDeps`              |
| conda    | conda-forge            | [x]    | micromamba/mamba/conda, Library/ layout       |
| vcpkg    | vcpkg                  | [x]    | triplet-aware install                         |

Tests: `t/204_xeno_providers_sandbox.t` (staged store promotion, all passing).

---

## 3. Probe providers (read-only discovery) & Alien bridge

- [x] `pkgconfig::`
- [x] `cmake::` (pure-Perl `*Config.cmake` scan + `CMAKE_PREFIX_PATH` lib/cmake walk + `cmake --find-package`)
- [x] `alien::` (`Alien::Base` introspection + MetaCPAN search + optional staged `cpanm` install)
- [x] `system::` (pkg-config / headers / libs heuristics)
- [x] `Xeno::Alien` (`Alien::Base`-compatible drop-in bridge for MakeMaker, Module::Build, Inline::C, FFI)
- [x] `Xeno->mb_args` / `mb_args_from_meta` (`Module::Build`)

Tests: `t/206_xeno_provider_alien.t`, `t/502_alien_mb.t` (all passing).

---

## 4. Tools

- [x] `Xeno::Tool::Make` (jobs, verbose, config vars, install, `nmake`/`gmake`/`mingw32-make`)
- [x] `Xeno::Tool::Cmake` (generator, build dir, install prefix, cross toolchain)
- [x] `$ctx->tool_bin($name)` / `$ctx->run_tool($name, @args)` prioritizing sandboxed `requires_tool` receipts
- [x] Map `Xeno::Build` `cmake` / `make` drivers onto `Xeno::Tool::*`

Tests: `t/105_tools.t` (all passing).

---

## 5. Resolver, CLI & UX

- [x] `%SYSTEM_MUTATING_PROVS` includes `pkg` and `winget`
- [x] `%EXTERNAL_PROVS` covers all staged providers (`conan conda vcpkg cargo go npm bun pip uv nuget github scoop nix`)
- [x] Read-only `Xeno::Resolver->info` / `xeno info` (never triggers builds)
- [x] Full `Xeno::CLI` parity (`fetch`, `env`, `exec`, `search`, `scan`, `list`, `download`, `export`, `import`, `clean`, `test`, `repo`, `add-repo`, `list-repo`, `rm-repo`, `update-repo`, `--depgraph`, `doctor`, `new`)
- [x] `Xeno::UX` 3-tier Windows backend (`Win32::API` → `Affix` → plain-text cooked fallback)

---

## 6. Tests

- [x] Core unit tests (`020_xeno_abi.t`, `050_xeno_version.t`, `051_xeno_spec.t`, `103_store_patch_lock.t`, `104_resolver.t`, `105_tools.t`, `720_cli_doctor.t`)
- [x] Provider tests (`201_xeno_provider_xrepo.t`, `202_xeno_provider_github.t`, `203_xeno_providers_system.t`, `204_xeno_providers_sandbox.t`, `205_xeno_providers_dispatch.t`, `206_xeno_provider_alien.t`)
- [x] Integration tests (`500_ffi.t`, `501_xs.t`, `502_alien_mb.t`)

---

## 7. Recipe & build parity

- [x] xmake-style `patch`/`patches` arguments, globs, dirs, archives, URLs, `reverse`, `strip`, `subdir`, `when`
- [x] Patch identities folded into `recipe_hash`
- [x] Automatic build-system detection (`cmake`, `meson`, `autotools`, `make`, `cargo`, `zig`)
- [x] 9 starter recipes ported (`cmake`, `curl`, `fmt`, `libpng`, `libsdl3`, `ninja`, `openssl`, `sqlite3`, `zlib`)

---

## 8. Docs / packaging (remaining release chores)

- [x] `lib/Xeno.pod` (source for `README.md`)
- [x] `lib/Xeno/Provider.pod`, `lib/Xeno/Alien.pod`, `lib/Xeno/Repo.pod`, `lib/Xeno/Patch.pod`, `lib/Xeno/Tool/Cmake.pod`, `lib/Xeno/Tool/Make.pod`
- [x] `docs/spec.md` updated
- [ ] Per-provider pods (`lib/Xeno/Provider/*.pod`) if desired for MetaCPAN indexing
- [ ] Regenerate `README.md` from `lib/Xeno.pod`, update `MANIFEST`, and add `Changes.md` release entry

## 9. xrepo porting / recipe DSL gaps (recorded during port)

- [x] Recipe DSL renamed to xrepo-aligned primary names: add_urls, add_configs/add_config, add_version/add_versions, add_deps, add_tool_deps, add_recommends, add_conflicts, add_extsources, add_patches, add_component(s), add_cmake_args/add_syslinks/add_frameworks, on_install/on_test (+ existing on_load/on_prepare/on_configure). Old DSL names removed from loader (no compat shims; project not public).
- [x] recipes/7/7zip.pl renamed to canonical recipes/7/7z.pl (name matches xrepo package id).
- [x] Xeno::Recipe::find_recipe now prefers package-dir layout (recipes/<shard>/<name>/xenofile.pl) and also supports flat recipes/<shard>/<name>.pl for local work. xenofile.pl default name derives from parent dir.
- [ ] Patch/port asset resolution: add_patches path entries are resolved relative to CWD today; build applies local files but does not yet resolve path relative to the recipe file dir. (Needed for xrepo-style patches/ and port/ assets beside recipe; xrepo has 717 non-xmake.lua files: 513 .patch, 102 .diff, plus rules/port snippets.)
- [ ] xmake package APIs/features not mapped (record inline as # TODO: ... in recipes): add_versionfiles/version-file imports, dynamic URL/version functions (set_urls(..., version=function), git refs/commit dates), on_check/on_fetch/on_component/package tools, mark_as_pathenv, add_runenvs semantics, platform/host-gated add_urls/add_versions/install, component exports, toolchain registration (set_toolchains/add_toolchains), package:addenv vs receipt env model, and xmake script helpers (os.vrunv-style, import(...), package:dep() during load).
- [ ] Recipe-local gaps found by evaluation: recipes/n/ndk.pl is a stub (xrepo uses versionfiles + computed URLs); recipes/f/filc.pl only has linux x86_64 URLs/versions in xrepo but Xeno cannot gate URL/version by host yet.
- [ ] Porting workflow: port xrepo packages into recipes/<shard>/<name>/xenofile.pl (or flat .pl for simple cases), keep 1:1 name mapping, copy/translate patches/port assets into the package dir, and mark unmapped xmake constructs inline + here.
