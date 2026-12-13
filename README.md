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
my %meta_mb = Xeno->mb_args_from_meta('META.json');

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

Accessors and ABI helpers. `Xeno->perl_abi` delegates to ["perl\_abi( \[...\] )" in Xeno::ABI](https://metacpan.org/pod/Xeno%3A%3AABI#perl_abi); use
["host\_abi( \[...\] )" in Xeno::ABI](https://metacpan.org/pod/Xeno%3A%3AABI#host_abi) when querying the host ABI without an instance. `repo()` lazily constructs a
[Xeno::Repo](https://metacpan.org/pod/Xeno%3A%3ARepo) registry manager.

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

Forces recipe-backed packages to rebuild and runs their `test`/`on_test` verification hooks. `skip_test => true`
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

# SEE ALSO

[Xeno::Provider](https://metacpan.org/pod/Xeno%3A%3AProvider), [Xeno::Alien](https://metacpan.org/pod/Xeno%3A%3AAlien), [Xeno::Resolver](https://metacpan.org/pod/Xeno%3A%3AResolver), [Xeno::Build](https://metacpan.org/pod/Xeno%3A%3ABuild), [Xeno::Store](https://metacpan.org/pod/Xeno%3A%3AStore), [Xeno::Repo](https://metacpan.org/pod/Xeno%3A%3ARepo), [Xeno::Patch](https://metacpan.org/pod/Xeno%3A%3APatch),
[Xeno::Lockfile](https://metacpan.org/pod/Xeno%3A%3ALockfile), [Xeno::Meta](https://metacpan.org/pod/Xeno%3A%3AMeta), [Xeno::Receipt](https://metacpan.org/pod/Xeno%3A%3AReceipt), [Xeno::ABI](https://metacpan.org/pod/Xeno%3A%3AABI), [Xeno::CLI](https://metacpan.org/pod/Xeno%3A%3ACLI), [Xeno::UX](https://metacpan.org/pod/Xeno%3A%3AUX)

# AUTHOR

Sanko Robinson - [https://github.com/sanko](https://github.com/sanko)

# COPYRIGHT

Copyright (C) 2026 by Sanko Robinson.

This library is free software; you can redistribute it and/or modify it under the terms of the Artistic License 2.0.
