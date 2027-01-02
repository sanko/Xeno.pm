# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [v0.0.4] - 2027-01-02

### Changed

- Moved to Dist::Build

### Fixed

- Preserve link-time rpaths during `cmake --install` on non-Windows targets

### Added

- `Xeno::ABI`: `ndk_version()` helper checking `ANDROID_NDK_VER` / `ANDROID_NDK_VERSION` and `source.properties`
- `Xeno::Recipe`: `effective_options_spec()` and `$option_rules` to support multiple conditional `add_configs` definitions for the same option without overwriting earlier defaults
- `Xeno::Recipe::Context`: `add_patches()` / `patches()`, `find_package()`, and `ndk_version()` helpers
- `Xeno::Build::Context`: `xmake_install()`, `library_deps()`, and `ndk_version()` helpers
- `Xeno::Receipt`: `is_system()` and `is_sandbox()` convenience accessors

## [v0.0.3] - 2026-12-26

### Fixed

- Allow unversioned xenofiles
- Some platform fixes (not enough but some...)

## [v0.0.2] - 2026-12-26

### Fixed

- ...release to PAUSE from the nice and neat main branch and not the garbage filled dev branch, stupid.

## [v0.0.1] - 2026-12-26

### Added

- Everything.

### Changed

- It exists!

### Fixed

- This project not existing.

[Unreleased]: https://github.com/sanko/Xeno.pm/compare/v0.0.4...HEAD
[v0.0.4]: https://github.com/sanko/Xeno.pm/compare/v0.0.3...v0.0.4
[v0.0.3]: https://github.com/sanko/Xeno.pm/compare/v0.0.2...v0.0.3
[v0.0.2]: https://github.com/sanko/Xeno.pm/compare/v0.0.1...v0.0.2
[v0.0.1]: https://github.com/sanko/Xeno.pm/releases/tag/v0.0.1
