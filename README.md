# NAME

Xeno - Cross-ecosystem C/C++ package resolver, sandboxed builder, and FFI/XS metadata engine

# SYNOPSIS

```perl
use v5.40;
use Xeno;

# In Makefile.PL (ExtUtils::MakeMaker) matching Perl's compiled ABI:
my %xs = Xeno->xs_args('libsdl3@^3.4');

# In Build.PL (Module::Build):
my %mb = Xeno->mb_args('libsdl3@^3.4');

# Or declaratively from CPAN META.json's x_xeno section:
my %meta_xs = Xeno->xs_args_from_meta('META.json');
my %meta_mb = Xeno->xs_args_from_meta('META.json');

# For FFI (Affix / FFI::Platypus):
my $sdl = Xeno->receipt('libsdl3@^3.4');
Xeno->activate_env($sdl);
my $dll = $sdl->primary_shared_lib;

# Shell one-liner (auto-exports :dsl when run under -e / -E / -):
# perl -MXeno -e 'install "ninja"'
```

# DESCRIPTION

`Xeno` is the top-level programmatic facade over [Xeno::Resolver](https://metacpan.org/pod/Xeno%3A%3AResolver), [Xeno::Build](https://metacpan.org/pod/Xeno%3A%3ABuild), [Xeno::Store](https://metacpan.org/pod/Xeno%3A%3AStore), [Xeno::Probe](https://metacpan.org/pod/Xeno%3A%3AProbe),
[Xeno::Repo](https://metacpan.org/pod/Xeno%3A%3ARepo), [Xeno::Lockfile](https://metacpan.org/pod/Xeno%3A%3ALockfile), [Xeno::Meta](https://metacpan.org/pod/Xeno%3A%3AMeta), and [Xeno::Alien](https://metacpan.org/pod/Xeno%3A%3AAlien).

When imported normally in modules, scripts, `Makefile.PL`, or `Build.PL`, `use Xeno;` leaves the caller's namespace
completely clean. When `caller(0)` detects package `main` executing via `-e`, `-E`, or standard input (`-`),
`:dsl` functions are automatically exported unless suppressed with `use Xeno ();`.

# CLI OVERVIEW

Xeno ships the `xeno` command-line tool ([Xeno::CLI](https://metacpan.org/pod/Xeno%3A%3ACLI)) with an interactive terminal UI ([Xeno::UX](https://metacpan.org/pod/Xeno%3A%3AUX), falling back
cleanly to `Affix` or plain-text mode when `Win32::API` is absent):

```python
xeno install libsdl3@^3.4 --menu      # Interactive feature selection & live task monitor
xeno info curl                        # Read-only metadata, options, and install status
xeno info --depgraph --format dot curl
xeno fetch --cflags --libs fmt        # Compiler & linker flags
xeno search xrepo::ffmpeg             # Search recipes and external providers
xeno exec ninja -- --version          # Run inside package environment
xeno env --shell pwsh libsdl3         # Print shell environment delta
xeno lock -f xeno.lock zlib fmt       # Generate cross-target lockfile
xeno install --locked --lock xeno.lock
xeno list -v                          # List installed store slots
xeno scan                             # Verify store integrity
xeno export -o fmt.tar.gz fmt         # Portable store slot export/import
xeno import -i fmt.tar.gz
xeno gc --dry-run                     # Mark-and-sweep unreferenced store slots
xeno providers --all                  # List available package providers
xeno doctor                           # Diagnose compilers, tools, FFI, and store health
xeno new mylib --github owner/mylib   # Scaffold a new recipe
```

# CONSTRUCTOR AND ATTRIBUTES

## `new( ... )`

```perl
my $xeno = Xeno->new(
    store       => $store,
    target_abi  => $abi,
    host_abi    => $host_abi,
    no_system   => false,
    dist_dirs   => \@dist_dirs,
    recipe_dirs => \@recipe_dirs,
    repo_dir    => $repo_dir,
    repo        => $repo,
    probe_opts  => \%probe_opts
);
```

Creates an isolated `Xeno` session instance.

## `default( )`

```perl
my $xeno = Xeno->default;
```

Returns the process-wide default `Xeno` singleton used when calling class methods or exported DSL functions.

## `store( )` / `target_abi( )` / `host_abi( )` / `perl_abi( ... )` / `no_system( )` / `repo( )`

Accessors and ABI helpers. `Xeno->perl_abi` delegates to ["perl\_abi( \[...\] )" in Xeno::ABI](https://metacpan.org/pod/Xeno%3A%3AABI#perl_abi); use ["host\_abi(
\[...\] )" in Xeno::ABI](https://metacpan.org/pod/Xeno%3A%3AABI#host_abi) when querying the host ABI without an instance. `repo()` lazily constructs a [Xeno::Repo](https://metacpan.org/pod/Xeno%3A%3ARepo) registry manager.

# METHODS AND DSL FUNCTIONS

## `install( @specs, [...] )` / `ensure( @specs, [...] )`

```perl
my $receipt = Xeno->install('libsdl3@^3.4', with => ['wayland']);
# Or in -e one-liner: install 'ninja';
```

Resolves, builds (when not already cached in store/system), pins root artifacts in `.roots/`, and returns the combined
transitive [Xeno::Receipt](https://metacpan.org/pod/Xeno%3A%3AReceipt) (or list of closures in list context). Supports `locked => true`, `lockfile =>
$path`, `force => true`, and `skip_test => true`. `ensure(...)` is an alias for `install(...)`.

## `resolve( @specs, [...] )`

```perl
my $receipt = Xeno->resolve('zlib@^1.3');
```

Resolves/builds `@specs` without pinning new roots in `.roots/`.

## `receipt( @specs, [...] )`

```perl
my $receipt = Xeno->receipt('boost/filesystem,system@>=1.80');
```

Resolves `@specs`, applies any `/components` projection via ["for\_components( @names )" in Xeno::Receipt](https://metacpan.org/pod/Xeno%3A%3AReceipt#for_components-names), and returns
the merged closure [Xeno::Receipt](https://metacpan.org/pod/Xeno%3A%3AReceipt).

## `xs_args( @specs, [...] )`

```perl
my %mm_args = Xeno->xs_args('openssl@^3.0');
# ( INC => '...', LIBS => ['...'] )
```

Resolves `@specs` targeting ["perl\_abi( \[...\] )" in Xeno::ABI](https://metacpan.org/pod/Xeno%3A%3AABI#perl_abi) (so Windows Strawberry MinGW vs. MSVC ABIs always match
Perl's own compiler) and returns [ExtUtils::MakeMaker](https://metacpan.org/pod/ExtUtils%3A%3AMakeMaker)-compatible `INC` and `LIBS` arguments.

## `xs_args_from_meta( [$meta_path, ...] )`

```perl
my %mm_args = Xeno->xs_args_from_meta('META.json');
```

Reads `x_xeno` from `META.json` / `MYMETA.json` via [Xeno::Meta](https://metacpan.org/pod/Xeno%3A%3AMeta), resolves tools and target dependencies, and
returns `xs_args`.

## `mb_args( @specs, [...] )` / `mb_args_from_meta( [$meta_path, ...] )`

```perl
my %mb_args = Xeno->mb_args('zlib@^1.3');
# ( include_dirs => [...], extra_compiler_flags => [...], extra_linker_flags => [...] )
```

[Module::Build](https://metacpan.org/pod/Module%3A%3ABuild) equivalents of `xs_args` and `xs_args_from_meta`, targeting ["perl\_abi( \[...\] )" in Xeno::ABI](https://metacpan.org/pod/Xeno%3A%3AABI#perl_abi).

## `env( @specs, [...] )`

```perl
my $merged_env = Xeno->env('libsdl3');
```

Returns a non-destructive merged environment hashref (including `PATH`, `LD_LIBRARY_PATH`/`DYLD_LIBRARY_PATH`,
`PKG_CONFIG_PATH`, `CMAKE_PREFIX_PATH`) for `@specs`.

## `activate_env( $receipt_or_spec, [...] )`

```
Xeno->activate_env($receipt);
```

Applies the runtime environment of `$receipt_or_spec` onto `%ENV` in place (ensuring Windows transitive DLLs and tool
paths are active before FFI loading).

## `info( $spec, [...] )`

```perl
my $info = Xeno->info('zlib');
```

Performs a **read-only** inspection of `$spec` (checking recipes, store, system probes, or explicit providers without
triggering downloads or builds) and returns a metadata hashref including `version`, `installed`, `driver`,
`options`, `requires`, `extsources`, and `receipt` (when installed).

## `test( @specs, [...] )`

```perl
my $receipt = Xeno->test('zlib', skip_test => true);
```

Forces recipe-backed packages to rebuild and runs their `on_test` verification hooks. `skip_test => true`
rebuilds without running the hook.

## `cflags( @specs, [...] )` / `libs( @specs, [...] )` / `ffi_libs( @specs, [...] )`

```perl
my $cflags = Xeno->cflags('zlib');
my $libs   = Xeno->libs('zlib');
my $dll    = Xeno->ffi_libs('zlib');          # scalar: primary shared library
my @dlls   = Xeno->ffi_libs('zlib');          # list: all shared libraries
```

Convenience wrappers around `receipt(...)` that render compiler flags, linker flags, or shared-library paths.

## `fetch_info( @specs, [...] )`

```perl
my $info = Xeno->fetch_info('zlib');
# { includedirs => [...], linkdirs => [...], links => [...], defines => [...] }
```

Returns a hashref of raw arrays suitable for build-system or FFI integrations.

## `env_for( $specs, [...] )`

```perl
my ($receipt, $merged, $delta) = Xeno->env_for(['zlib', 'libpng'], base_env => \%ENV);
```

Combines `$specs` (a spec or arrayref of specs) into one receipt, applies its runtime environment to `base_env`
(default `%ENV`), and returns the combined receipt, the merged environment, and only the changed keys.

## `lock( \@specs, [...] )` / `install_locked( [$lockfile, ...] )`

```perl
my $lock = Xeno->lock(['zlib', 'fmt'], file => 'xeno.lock');
my @receipts = Xeno->install_locked('xeno.lock');
```

Generates, merges, and installs deterministic multi-target lockfiles via [Xeno::Lockfile](https://metacpan.org/pod/Xeno%3A%3ALockfile).

## `list( [...] )` / `export_package( $target, $dest, [...] )` / `import_package( $src, [...] )`

```perl
my @installed = Xeno->list( name => 'fmt' );
Xeno->export_package('fmt', 'fmt-11.0.2.tar.gz');
my $receipt = Xeno->import_package('fmt-11.0.2.tar.gz');
```

Lists installed store receipts (filterable by `name`, `version`, and `abi_key`) and exports or imports relocatable
store slots.

## `search( $pattern, [...] )` / `update( [...] )`

```perl
my @hits = Xeno->search('zlib');
Xeno->update;
```

Searches or updates configured recipe repositories via [Xeno::Repo](https://metacpan.org/pod/Xeno%3A%3ARepo).

## `providers( [...] )`

```perl
my @avail = Xeno->providers;
my @all   = Xeno->providers( all => true );
```

Lists registered providers filtered by the active target/host OS (or all providers when `all => true`).

# RECIPE COOKBOOK

Xeno recipes are declarative Perl files evaluated inside an isolated, disposable namespace (never leaking globals or
executing builds during `xeno info` or `xeno lock`). Always inspect target and host platforms through `$ctx` methods
(`$ctx->is_plat`, `$ctx->is_arch`, `$ctx->is_cross`, `$ctx->host_abi`) rather than `$^O` or
`%ENV`, so cross-target planning and lockfile generation remain deterministic on any host.

## Where Recipes Live & Discovery Order

Recipes use the first lowercase character of the package name as a shard directory (`a-z`, `0-9`, or `_` for other
prefixes):

```go
recipes/m/mylib/xenofile.pl    # Canonical package-dir layout (recommended)
recipes/m/mylib/patches/       # Sibling patches resolved relative to xenofile.pl
recipes/m/mylib/port/          # Sibling port assets (CMakeLists.txt, headers, etc.)
recipes/m/mylib/versions.txt   # Version table loaded via add_versionfiles
recipes/m/mylib.pl             # Flat sharded alternative for simple recipes
```

In `xenofile.pl`, `name` defaults to the parent directory name (`mylib`). Search precedence is:

- 1. Local override directories (`recipe_dirs`, `$ENV{XENO_RECIPES}`, or `./recipes`)
- 2. Synced Git recipe repositories and raw HTTPS fallback (`[Xeno::Repo](https://metacpan.org/pod/Xeno%3A%3ARepo)`)
- 3. Distribution-bundled recipes via `dist::mylib` (`recipes/` or `share/recipes/` inside the distribution root,
never falling back externally)

To scaffold a starter recipe:

```
xeno new mylib --github owner/mylib --version 1.2.0 --license MIT --desc "My C library"
```

## Recipe 1: A CMake Library with Options, Dependencies, and Verification

```perl
use v5.40;
use File::Spec ();

name        'mylib';
description 'Example CMake C/C++ library';
license     'MIT';
github      'owner/mylib';    # Sets default homepage and git_url
driver      'cmake';          # Built-in drivers: cmake, meson, autotools, make, cargo, zig, archive, header_only

add_configs shared => { type => 'bool',     default => true,  description => 'Build shared library' };
add_configs ssl    => { type => 'tristate', default => 'auto', description => 'Enable TLS support' };

add_urls(
    archive => 'https://github.com/owner/mylib/archive/refs/tags/v$(version).tar.gz',
    github  => 'https://github.com/owner/mylib.git',
);
add_versions(
    'archive:1.2.0' => '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef',
    'archive:1.1.0' => 'fedcba9876543210fedcba9876543210fedcba9876543210fedcba9876543210',
);

# Host build tools (resolved for host_abi) vs. target libraries (resolved for target_abi)
add_tool_deps 'cmake@>=3.20';
add_deps      'zlib@^1.3';
add_deps      'openssl@^3.0', when => sub ($ctx) { $ctx->option('ssl') eq 'on' };
add_deps      'internal_helper', private => 1;    # Linked during build, hidden from downstream consumers

# Declare system/external package aliases (read-only ones are probed before building)
add_extsources 'pkgconfig::mylib', 'apt::libmylib-dev', when => { plat => 'linux' };
add_extsources 'brew::mylib', when => { plat => 'macosx' };

on_load sub ($ctx) {
    $ctx->add_defines('MYLIB_STATIC') if !$ctx->is_shared;
    $ctx->add_frameworks('Security')  if $ctx->is_plat('macosx') && $ctx->option('ssl') eq 'on';
};

on_install sub ($ctx) {
    my @cmake_args = (
        '-DMYLIB_ENABLE_SSL=' . ( $ctx->option('ssl') eq 'on' ? 'ON' : 'OFF' ),
    );
    $ctx->cmake_install(\@cmake_args);
};

on_test sub ($ctx) {
    $ctx->check_csnippets( <<~'C', run => 1 );
        #include <mylib.h>
        int main(void) { return mylib_init() == 0 ? 0 : 1; }
        C
};
```

If a recipe declares `driver 'cmake'` (or `'meson'`, `'autotools'`, `'make'`, `'cargo'`, `'zig'`,
`'header_only'`) and omits `on_install`, Xeno runs that driver automatically using `add_cmake_args(...)` /
`driver`.

## Recipe 2: Patching, Port Assets, and Custom Builds

Local patches and `port/` directories placed next to `xenofile.pl` are resolved relative to the recipe directory, and
their SHA-256 digests are folded into `recipe_hash` so editing a patch automatically invalidates cached store slots:

```perl
use v5.40;
use File::Spec ();

kind 'library';    # name defaults to parent directory name
add_version '2.0.0' => {
    url              => 'https://example.invalid/legacy-$(version).tar.gz',
    sha256           => 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
    strip_components => 1,
};

# Applies all .patch files in patches/ next to xenofile.pl
add_patches '*', 'patches/*.patch', strip => 1;
add_tool_deps 'cmake@>=3.16';

on_install sub ($ctx) {
    # Copy custom port/CMakeLists.txt into extracted source tree
    $ctx->copy_port( 'port', $ctx->src_dir );
    $ctx->cmake_install( ['-DBUILD_TESTING=OFF'] );
};

on_test sub ($ctx) {
    my $hdr = File::Spec->catfile( $ctx->stage_dir, 'include', 'legacy.h' );
    die "Missing header: $hdr\n" unless -f $hdr;
};
```

## Recipe 3: Version Files, Gated URLs, Custom Checks/Probes, and Relocatable Toolchains

For binaries, SDKs, and toolchains with platform-specific downloads, external version tables (`versions.txt`
containing `<version> <sha256>` lines), custom readiness checks, or stage-relative environment
variables:

```perl
use v5.40;
use File::Spec ();
use Xeno::Version ();

kind        'toolchain';
description 'Example toolchain with gated archives and relocatable env';

# Transform $(version) dynamically and gate URLs / versions by target or host ABI
add_urls 'https://example.invalid/sdk-$(version)-linux-x64.tar.xz',
    when    => { plat => 'linux', arch => 'x64', host => 'linux' },
    version => sub ( $ver, $ctx ) { $ver =~ s/\./_/gr };

add_versionfiles 'versions.txt';

add_versions '3.0.0' => {
    url    => 'https://example.invalid/sdk-$(version)-win64.zip',
    sha256 => 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
}, when => { plat => 'windows', host => 'windows' };

# Optional: custom read-only system probe (skipped when --no-system or recipe:: is passed)
on_fetch sub ( $ctx, $opt ) {
    return undef unless -d '/opt/mysdk/bin';
    return { version => '3.0.0', bindirs => ['/opt/mysdk/bin'] };
};

# Validate platform/version combinations before building (allows extsources/fallback rescue)
on_check sub ($ctx) {
    if ( $ctx->is_plat('linux') && Xeno::Version::compare( $ctx->version, '2.0.0' ) < 0 ) {
        die "mysdk < 2.0.0 is unsupported on Linux\n";
    }
};

on_load sub ($ctx) {
    # Path-list variables (PATH, LD_LIBRARY_PATH, etc.) accumulate across add_env calls.
    # mark_as_pathenv anchors relative scalar values ('.', 'bin/tool') to the store prefix
    # and stores them relocatably via ${prefix} in .xeno/receipt.json.
    $ctx->add_env( 'PATH',       File::Spec->catdir( 'upstream', 'bin' ) );
    $ctx->add_env( 'MYSDK_HOME', '.' );
    $ctx->mark_as_pathenv('MYSDK_HOME');
};

on_install sub ($ctx) {
    Xeno::Util::copy_tree( $ctx->src_dir, $ctx->stage_dir );
    $ctx->add_bin_dirs( File::Spec->catdir( $ctx->stage_dir, 'upstream', 'bin' ) );
};

on_test sub ($ctx) {
    $ctx->run( 'mysdk-cc', '--version' );
};
```

## Recipe 4: Multi-Component Libraries

Components let consumers request only a subset of headers, link libraries, or defines (e.g., `mylib/core,network`)
while sharing a single compiled build in the store:

```perl
add_component core => (
    links   => ['mylib_core'],
    defines => ['MYLIB_CORE=1'],
);
on_component network => sub ( $ctx, $comp ) {
    push $comp->{links}->@*,    'mylib_net';
    push $comp->{requires}->@*, 'core';
    push $comp->{defines}->@*,  'MYLIB_NET=1' if $ctx->option('ssl') eq 'on';
};
```

## Testing, Using, and Distributing Your Recipe

- **Inspect metadata without building:**

    ```
    XENO_RECIPES=./recipes xeno info mylib
    XENO_RECIPES=./recipes xeno info --depgraph mylib
    ```

- **Force a clean build and run `on_test`:**

    ```
    XENO_RECIPES=./recipes xeno test mylib
    ```

- **Use from Perl (FFI, XS, or [Dist::Build::Xeno](https://metacpan.org/pod/Dist%3A%3ABuild%3A%3AXeno)):**

    ```perl
    # FFI (e.g., Affix):
    my $r = Xeno->new( recipe_dirs => ['./recipes'] )->receipt('mylib/network@^1.2');
    Xeno->activate_env($r);
    my $lib_path = $r->primary_shared_lib;

    # ExtUtils::MakeMaker / Module::Build:
    my %mm = Xeno->xs_args('mylib@^1.2');
    my %mb = Xeno->mb_args('mylib@^1.2');
    ```

- **Bundle recipes inside a CPAN distribution (`META.json` `x_xeno`):**

    Place your recipes under `recipes/` (or `share/recipes/`) in your distribution tarball, declare them in `META.json`
    under `x_xeno` (e.g. `"requires": ["dist::mylib@^1.2"]`), and consume them in `Makefile.PL`, `Build.PL`, or
    [Dist::Build](https://metacpan.org/pod/Dist%3A%3ABuild) via `Xeno->xs_args_from_meta`, `Xeno->mb_args_from_meta`, or `use_xeno( meta =>
    'META.json' )`.

# SEE ALSO

- [Xeno::Recipe](https://metacpan.org/pod/Xeno%3A%3ARecipe), [Xeno::Provider](https://metacpan.org/pod/Xeno%3A%3AProvider), [Xeno::Alien](https://metacpan.org/pod/Xeno%3A%3AAlien), [Xeno::Resolver](https://metacpan.org/pod/Xeno%3A%3AResolver), [Xeno::Build](https://metacpan.org/pod/Xeno%3A%3ABuild), [Xeno::Store](https://metacpan.org/pod/Xeno%3A%3AStore), [Xeno::Repo](https://metacpan.org/pod/Xeno%3A%3ARepo),
[Xeno::Patch](https://metacpan.org/pod/Xeno%3A%3APatch), [Xeno::Lockfile](https://metacpan.org/pod/Xeno%3A%3ALockfile), [Xeno::Meta](https://metacpan.org/pod/Xeno%3A%3AMeta), [Xeno::Receipt](https://metacpan.org/pod/Xeno%3A%3AReceipt), [Xeno::ABI](https://metacpan.org/pod/Xeno%3A%3AABI), [Xeno::CLI](https://metacpan.org/pod/Xeno%3A%3ACLI), [Xeno::UX](https://metacpan.org/pod/Xeno%3A%3AUX),
[Dist::Build::Xeno](https://metacpan.org/pod/Dist%3A%3ABuild%3A%3AXeno)
- [Alien::Base](https://metacpan.org/pod/Alien%3A%3ABase), [alienfile](https://metacpan.org/pod/alienfile)
- [https://xrepo.xmake.io/](https://xrepo.xmake.io/),  [https://packages.xmake.io/](https://packages.xmake.io/)

# AUTHOR

Sanko Robinson - [https://github.com/sanko](https://github.com/sanko)

# COPYRIGHT

Copyright (C) 2026 by Sanko Robinson.

This library is free software; you can redistribute it and/or modify it under the terms of the Artistic License 2.0.
