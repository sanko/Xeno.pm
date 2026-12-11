# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added
  - `Xeno::Repo` multi-repository recipe registry with `repos.json` persistence, local override lookup, sharded/flat discovery, Git sync, and raw HTTPS fallback.
  - `Xeno::Provider` adapter contract plus `Xeno::Provider::Github` pure-Perl GitHub Release asset scoring and installation.
  - CLI commands: `search`, `scan`, `list`, `download`, `export`, `import`, `clean`, `test`, `repo list|add|remove|sync`, and `info --depgraph [--format plain|dot|json]`.
  - Store transport and maintenance operations: `export_slot`, `import_slot`, `scan_packages`, `clean_cache`, `prune_work`.
  - `Xeno::Store` package listing/export helpers and API methods `Xeno->list`, `export_package`, `import_package`, `update`, `repo`.
  - Public API conveniences `Xeno->info`, `test`, `cflags`, `libs`, `ffi_libs`, `fetch_info`, `env_for`, and `search`, with list-form spec arguments supported throughout.
  - Recipe DSL support for per-source `driver`/`cmake_args`, GitHub `release`/`tag` assets, `subdir` relocation, and `source`/`driver` exposure to hooks.
  - Starter recipes: `cmake`, `curl`, `fmt`, `libpng`, `libsdl3`, `ninja`, `openssl`, `sqlite3`, `zlib`.
  - Tests covering repository lookup, store operations, shipped recipes, CLI extras, the GitHub provider, and the pure-Perl patch engine.

### Changed
  - Recipe evaluation resolves sources before prerequisites so `when` conditions can inspect `$ctx->source`.
  - Resolver recipe lookup falls back to `Xeno::Repo` when configured recipe directories miss.

### Fixed
  - `Xeno::UX`'s global `$SIG{__DIE__}` no longer terminates the process for exceptions handled by an enclosing `eval` or raised during compile-time module probing.
  - Build contexts now reflect the source entry actually acquired when a mirror/fallback source succeeds, so per-source drivers and arguments apply correctly.

[Unreleased]: /compare/v0.0.1...HEAD
[v0.0.1]: /releases/tag/v0.0.1
