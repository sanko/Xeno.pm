use v5.40;
use experimental qw[class builtin];
use lib '../../lib';
#
class Xeno::Recipe v0.0.1 {
    use Digest::SHA qw[sha256_hex];
    use File::Basename qw[basename dirname];
    use File::Find     ();
    use File::Glob     qw[bsd_glob];
    use File::Spec;
    use Xeno::ABI;
    use Xeno::Fetch;
    use Xeno::Recipe::Context;
    use Xeno::Spec;
    use Xeno::Util;
    use Xeno::Version::Constraint;
    #
    field $name               : param : reader;
    field $description        : param : reader = '';
    field $homepage           : param : reader = undef;
    field $license            : param : reader = undef;
    field $authors            : param = [];
    field $kind               : param : reader = 'library';
    field $github             : param : reader = undef;
    field $git_url            : param : reader = undef;
    field $driver             : param : reader = undef;
    field $driver_args        : param : reader = undef;
    field $file_path          : param : reader = undef;
    field $recipe_hash        : param : reader = undef;
    field $options_spec       : param = {};
    field $versions_spec      : param = {};
    field $version_order      : param = [];
    field $url_aliases        : param = {};
    field $url_alias_order    : param = [];
    field $prereqs_spec       : param : reader = [];
    field $extsources_spec    : param : reader = [];
    field $patches_spec       : param = [];
    field $components_spec    : param = {};
    field $component_order    : param = [];
    field $default_components : param = [];
    field $cmake_args_spec    : param = [];
    field $syslinks_spec      : param = [];
    field $frameworks_spec    : param = [];
    field $on_load_hooks      : param = [];
    field $prepare_hook       : param : reader = undef;
    field $configure_hook     : param : reader = undef;
    field $build_hook         : param : reader = undef;
    field $test_hook          : param : reader = undef;
    #
    my $EVAL_SEQ = 0;
    our $CURRENT_DEF;
    my %VALID_KINDS     = map { $_ => true } qw[library header_only binary toolchain meta];
    my %VALID_OPT_TYPES = map { $_ => true } qw[bool tristate enum path string];
    my %PREREQ_OPT_KEYS = map { $_ => true } qw[when private configs opts with without version];
    ADJUST {
        die "Recipe 'name' must be a non-empty string\n" unless defined $name && $name =~ /\S/;
        die "Invalid recipe kind '$kind'\n"              unless defined $kind && $VALID_KINDS{$kind};
        if ( defined $github && $github ne '' ) {
            $homepage //= "https://github.com/$github";
            $git_url  //= "https://github.com/$github.git";
        }
        $authors = [ ref($authors) eq 'ARRAY' ? $authors->@* : ( defined($authors) ? ($authors) : () ) ];
    }
    my sub coerce_bool ( $val, $opt_name ) {
        return true  if builtin::is_bool($val) && $val;
        return false if builtin::is_bool($val) && !$val;
        my $s = lc trim( $val // '' );
        return true  if $s =~ /\A(?:1|true|yes|on)\z/;
        return false if $s =~ /\A(?:0|false|no|off)\z/;
        die "Invalid boolean value '" . ( $val // 'undef' ) . "' for option '$opt_name'\n";
    }
    my sub coerce_tristate ( $val, $opt_name ) {
        return 'on'  if builtin::is_bool($val) && $val;
        return 'off' if builtin::is_bool($val) && !$val;
        my $s = lc trim( $val // '' );
        return 'on'   if $s =~ /\A(?:1|true|yes|on)\z/;
        return 'off'  if $s =~ /\A(?:0|false|no|off)\z/;
        return 'auto' if $s eq 'auto';
        die "Invalid tristate value '" . ( $val // 'undef' ) . "' for option '$opt_name' (expected on|off|auto)\n";
    }
    my sub eval_when ( $pred, $ctx ) {
        return true unless defined $pred;
        return $pred->($ctx) ? true : false if ref($pred) eq 'CODE';
        if ( !ref($pred) ) {
            if ( $pred =~ /\A\+(.+)\z/ ) {
                my $v = $ctx->option($1);
                return defined($v) && ( builtin::is_bool($v) ? $v : ( $v ne 'off' && $v ne '0' && $v ne '' ) );
            }
            if ( $pred =~ /\A-(.+)\z/ ) {
                my $v = $ctx->option($1);
                return !defined($v) || ( builtin::is_bool($v) ? !$v : ( $v eq 'off' || $v eq '0' || $v eq '' ) );
            }
            if ( $pred =~ /\A([^=]+)=(.+)\z/ ) {
                my ( $k, $want ) = ( trim($1), trim($2) );
                my $got = $ctx->option($k);
                return defined($got) && "$got" eq $want;
            }
            die "Invalid string 'when' predicate '$pred'\n";
        }
        die "Invalid 'when' predicate (expected CODE, HASH ref, or option string)\n" unless ref($pred) eq 'HASH';
        if ( defined $pred->{plat} ) {
            my @plats = ref( $pred->{plat} ) eq 'ARRAY' ? $pred->{plat}->@* : ( $pred->{plat} );
            return false unless $ctx->is_plat(@plats);
        }
        if ( defined $pred->{arch} ) {
            my @archs = ref( $pred->{arch} ) eq 'ARRAY' ? $pred->{arch}->@* : ( $pred->{arch} );
            return false unless $ctx->is_arch(@archs);
        }
        if ( defined $pred->{cross} ) {
            return false if !!$ctx->is_cross != !!$pred->{cross};
        }
        if ( defined $pred->{libc} ) {
            my @libcs = ref( $pred->{libc} ) eq 'ARRAY' ? $pred->{libc}->@* : ( $pred->{libc} );
            return false unless grep { lc($_) eq $ctx->abi->libc } @libcs;
        }
        if ( defined $pred->{linkage} ) {
            return false unless lc( $pred->{linkage} ) eq ( $ctx->is_shared ? 'shared' : 'static' );
        }
        if ( my $opts = $pred->{option} // $pred->{options} ) {
            for my ( $k, $want )( $opts->%* ) {
                my $got = $ctx->option($k);
                return false if !defined($got) || "$got" ne "$want";
            }
        }
        return true;
    }
    my sub looks_like_git_url ($u) {
        return false unless defined $u;
        return true if $u =~ m{\Agit(?:[+][a-z0-9_-]+)?://}i || $u =~ m{\.git\z}i || $u =~ m{\Agit@[^:]+:}i;
        return false;
    }
    my sub _patch_dir_digest ($dir) {
        my @entries;
        File::Find::find(
            {   no_chdir => 1,
                wanted   => sub {
                    return unless -f $File::Find::name;
                    my $rel = File::Spec->abs2rel( $File::Find::name, $dir );
                    $rel =~ s{\\}{/}g;
                    push @entries, $rel . "\0" . sha256_hex( Xeno::Util::read_bytes($File::Find::name) );
                }
            },
            $dir
        );
        return sha256_hex( join( "\n", sort @entries ) );
    }
    my sub _looks_like_url ($s) {
        return defined($s) && !ref($s) && $s =~ m{\A(?:https?|ftp|file)://}i;
    }
    my sub _patch_specs_from (@list) {
        my @out;
        my $i = 0;
        while ( $i < @list ) {
            my $e = $list[$i];
            if ( ref($e) eq 'ARRAY' ) {
                push @out, _patch_specs_from( $e->@* );
                $i++;
                next;
            }
            if ( ref($e) eq 'HASH' ) {
                push @out, { $e->%* };
                $i++;
                next;
            }
            if ( defined $e && !ref($e) && $e =~ /\S/ ) {
                my %p = _looks_like_url($e) ? ( url => $e ) : ( path => $e );
                if ( $i + 1 < @list && defined $list[ $i + 1 ] && !ref( $list[ $i + 1 ] ) && $list[ $i + 1 ] =~ /\A[0-9a-fA-F]{64}\z/ ) {
                    $p{sha256} = $list[ ++$i ];
                }
                push @out, \%p;
            }
            $i++;
        }
        return @out;
    }
    my sub _finalize_patch_meta ($p) {
        return if defined $p->{sha256};
        if ( defined $p->{path} ) {
            my $path = $p->{path};
            die "Patch path '$path' does not exist (recipe '" . ( $CURRENT_DEF->{name} // '?' ) . "')\n" unless -e $path;
            $p->{sha256} = -d $path ? _patch_dir_digest($path) : sha256_hex( Xeno::Util::read_bytes($path) );
        }
        elsif ( defined $p->{content} ) {
            $p->{sha256} = sha256_hex( $p->{content} );
        }
        return;
    }

    sub shard_for ( $class, $pkg_name ) {
        die "Package name must be non-empty\n" unless defined $pkg_name && $pkg_name =~ /\S/;
        my $clean = trim($pkg_name);
        die "Unsafe package name '$pkg_name'\n" if $clean =~ /(?:\.\.|[\\\/]|\0)/;
        my $ch = lc substr( $clean, 0, 1 );
        return $ch =~ /\A[a-z0-9]\z/ ? $ch : '_';
    }

    sub default_repo_dir ($class) {
        return File::Spec->catdir( Xeno::Util::default_cache_dir(), 'repos', 'default' );
    }

    sub sync_repo ( $class, %opts ) {
        require Xeno::Repo;
        my $repo_dir = $opts{repo_dir} // $class->default_repo_dir;
        my $url      = $opts{url} // $ENV{XENO_REPO_URL} // 'https://github.com/xenofiles/recipes.git';
        my $repo     = Xeno::Repo->new( repos => [ { name => 'default', url => $url } ] );
        $repo->sync_repo( { name => 'default', url => $url }, %opts, update => true );
        return $repo_dir;
    }

    sub find_recipe ( $class, $pkg_name, %opts ) {
        my $shard = $class->shard_for($pkg_name);
        my @candidates;
        my $push_base = sub ($base) {

            # Canonical package-dir layout (xrepo-style): <base>/<shard>/<name>/xenofile.pl
            push @candidates, File::Spec->catfile( $base, $shard, $pkg_name, 'xenofile.pl' );
            push @candidates, File::Spec->catfile( $base, $shard, $pkg_name, "$pkg_name.pl" );

            # Flat layout
            for my $ext (qw[pl pm]) {
                push @candidates, File::Spec->catfile( $base, $shard, "$pkg_name.$ext" );
                push @candidates, File::Spec->catfile( $base, "$pkg_name.$ext" );
            }
        };
        if ( $opts{dist} ) {
            my @dist_roots = $opts{dist_dirs} ? $opts{dist_dirs}->@* : grep { defined $_ && $_ ne '' } ( $ENV{XENO_DIST_DIR}, '.' );
            for my $root (@dist_roots) {
                $push_base->( File::Spec->catdir( $root, 'recipes' ) );
                $push_base->( File::Spec->catdir( $root, 'share', 'recipes' ) );
            }
            if ( $opts{dist_recipe_dirs} ) {
                for my $base ( $opts{dist_recipe_dirs}->@* ) { $push_base->($base) }
            }
        }
        else {
            my @local_dirs = $opts{recipe_dirs} ? $opts{recipe_dirs}->@* : ();
            if ( !@local_dirs ) {
                if ( defined $ENV{XENO_RECIPES} && $ENV{XENO_RECIPES} ne '' ) {
                    my $sep = Xeno::Util::is_windows_os($^O) ? ';' : ':';
                    push @local_dirs, grep { $_ ne '' } split /\Q$sep\E/, $ENV{XENO_RECIPES};
                }
                push @local_dirs, File::Spec->catdir( '.', 'recipes' );
            }
            for my $dir (@local_dirs) { $push_base->($dir) }
            my $repo_dir = exists $opts{repo_dir} ? $opts{repo_dir} : $class->default_repo_dir;
            if ( defined $repo_dir && $repo_dir ne '' ) {
                $push_base->( File::Spec->catdir( $repo_dir, 'recipes' ) );
                $push_base->($repo_dir);
            }
        }
        for my $p (@candidates) { return $p if -f $p; }
        return undef;
    }

    sub load_file ( $class, $path ) {
        die "Recipe file '$path' does not exist\n" unless defined $path && -f $path;
        my $bytes          = Xeno::Util::read_bytes($path);
        my $hash           = sha256_hex($bytes);
        my $src            = Xeno::Util::read_text($path);
        my $base           = basename($path);
        my ($default_name) = $base =~ /\A(.+?)(?:\.pl)?\z/;
        if ( defined $default_name && $default_name eq 'xenofile' ) {
            my $dir = basename( dirname($path) );
            $default_name = $dir if defined $dir && $dir ne '' && $dir ne '.';
        }
        my $def = {
            name               => $default_name,
            description        => '',
            authors            => [],
            homepage           => undef,
            license            => undef,
            kind               => 'library',
            options            => {},
            versions           => {},
            version_order      => [],
            url_aliases        => {},
            url_alias_order    => [],
            prereqs            => [],
            extsources         => [],
            patches            => [],
            components         => {},
            component_order    => [],
            default_components => [],
            cmake_args         => [],
            syslinks           => [],
            frameworks         => [],
            on_load            => []
        };
        my $seq = ++$EVAL_SEQ;
        my $pkg = "Xeno::Recipe::_Eval::R$seq";
        {
            no strict 'refs';
            no warnings 'redefine';

            # Metadata names are stable and already xrepo-shaped.
            *{"${pkg}::name"}        = sub ( $v = undef ) { $CURRENT_DEF->{name}        = $v if defined $v; $CURRENT_DEF->{name} };
            *{"${pkg}::description"} = sub ( $v = undef ) { $CURRENT_DEF->{description} = $v if defined $v; $CURRENT_DEF->{description} };
            *{"${pkg}::homepage"}    = sub ( $v = undef ) { $CURRENT_DEF->{homepage}    = $v if defined $v; $CURRENT_DEF->{homepage} };
            *{"${pkg}::license"}     = sub ( $v = undef ) { $CURRENT_DEF->{license}     = $v if defined $v; $CURRENT_DEF->{license} };
            *{"${pkg}::authors"}     = sub (@vals) {
                push @{ $CURRENT_DEF->{authors} }, map { ref($_) eq 'ARRAY' ? @$_ : $_ } @vals if @vals;
                return @{ $CURRENT_DEF->{authors} };
            };
            *{"${pkg}::author"}         = *{"${pkg}::authors"};
            *{"${pkg}::kind"}           = sub ( $v = undef ) { $CURRENT_DEF->{kind}    = $v if defined $v; $CURRENT_DEF->{kind} };
            *{"${pkg}::github"}         = sub ( $v = undef ) { $CURRENT_DEF->{github}  = $v if defined $v; $CURRENT_DEF->{github} };
            *{"${pkg}::git_url"}        = sub ( $v = undef ) { $CURRENT_DEF->{git_url} = $v if defined $v; $CURRENT_DEF->{git_url} };
            *{"${pkg}::github_release"} = sub ( $fn, %o ) { return { github_release => $fn, %o } };
            *{"${pkg}::github_archive"} = sub (%o) { return { github_archive => ( $o{tag} // '$(version)' ), strip_components => 1, %o } };
            *{"${pkg}::driver"}         = sub ( $d = undef, @args ) {
                return $CURRENT_DEF->{driver} unless defined $d;
                $CURRENT_DEF->{driver}      = $d;
                $CURRENT_DEF->{driver_args} = @args == 1 ? $args[0] : \@args if @args;
            };
            my $add_urls = sub (@args) {
                return unless @args;
                if ( ref( $args[-1] ) eq 'HASH' && defined $args[-1]{alias} ) {
                    my $meta = pop @args;
                    my $al   = $meta->{alias};
                    push @{ $CURRENT_DEF->{url_alias_order} },  $al unless exists $CURRENT_DEF->{url_aliases}{$al};
                    push @{ $CURRENT_DEF->{url_aliases}{$al} }, @args;
                    return;
                }
                if ( @args >= 2 &&
                    !ref( $args[0] )   &&
                    $args[0] !~ m{://} &&
                    ( ref( $args[1] ) eq 'ARRAY' || ( defined( $args[1] ) && $args[1] =~ m{://|git@} ) ) ) {
                    die "Aliased add_urls(...) expects key => value pairs\n" unless @args % 2 == 0;
                    for ( my $i = 0; $i < @args; $i += 2 ) {
                        my ( $al, $val ) = ( $args[$i], $args[ $i + 1 ] );
                        my @list = ref($val) eq 'ARRAY' ? @$val : ($val);
                        push @{ $CURRENT_DEF->{url_alias_order} },  $al unless exists $CURRENT_DEF->{url_aliases}{$al};
                        push @{ $CURRENT_DEF->{url_aliases}{$al} }, @list;
                    }
                }
                else {
                    push @{ $CURRENT_DEF->{url_alias_order} },      'default' unless exists $CURRENT_DEF->{url_aliases}{default};
                    push @{ $CURRENT_DEF->{url_aliases}{default} }, @args;
                }
            };
            *{"${pkg}::add_urls"} = $add_urls;
            my $add_configs = sub ( $opt_name, @rest ) {
                my $norm;
                if ( @rest == 0 ) {
                    $norm = { type => 'bool', default => false };
                }
                elsif ( @rest == 1 && ref( $rest[0] ) eq 'HASH' ) {
                    $norm = { %{ $rest[0] } };
                }
                elsif ( @rest == 1 ) {
                    $norm = { type => builtin::is_bool( $rest[0] ) ? 'bool' : 'string', default => $rest[0] };
                }
                else {
                    $norm = {@rest};
                }
                $norm->{description} //= $norm->{desc} if defined $norm->{desc};
                $norm->{type}        //= builtin::is_bool( $norm->{default} ) ? 'bool' : 'string';
                die "Invalid option type '$norm->{type}' for '$opt_name'\n" unless $VALID_OPT_TYPES{ $norm->{type} };
                $CURRENT_DEF->{options}{$opt_name} = $norm;
            };
            *{"${pkg}::add_configs"} = $add_configs;
            *{"${pkg}::add_config"}  = $add_configs;
            my $add_version;
            $add_version = sub (@args) {
                my ( $ver_key, $src_spec ) = @args[ 0, 1 ];
                if ( @args >= 4 && @args % 2 == 0 && !ref($ver_key) && defined($src_spec) && !ref($src_spec) ) {
                    my $bulk = 1;
                    for ( my $i = 1; $i < @args; $i += 2 ) {
                        if ( !defined $args[$i] || ref( $args[$i] ) || $args[$i] !~ /\A[0-9a-fA-F]{64}\z/ ) {
                            $bulk = 0;
                            last;
                        }
                    }
                    if ($bulk) {
                        for ( my $i = 0; $i < @args; $i += 2 ) { $add_version->( $args[$i], $args[ $i + 1 ] ); }
                        return;
                    }
                }
                my ( $alias, $ver ) = ( "$ver_key" =~ /\A([A-Za-z_][A-Za-z0-9_-]*):(.+)\z/ ) ? ( $1, $2 ) : ( 'default', $ver_key );
                if ( !exists $CURRENT_DEF->{versions}{$ver} ) {
                    push @{ $CURRENT_DEF->{version_order} }, $ver;
                    $CURRENT_DEF->{versions}{$ver} = { entries => {}, order => [] };
                }
                my $bucket = $CURRENT_DEF->{versions}{$ver};
                push @{ $bucket->{order} }, $alias unless exists $bucket->{entries}{$alias};
                $bucket->{entries}{$alias} = $src_spec;
            };
            *{"${pkg}::add_version"}  = $add_version;
            *{"${pkg}::add_versions"} = $add_version;
            my $make_dep_adder = sub ($ptype) {
                return sub (@args) {
                    my ( @specs, %opts );
                    while (@args) {
                        my $item = shift @args;
                        if ( ref($item) eq 'HASH' ) {
                            die "Unexpected extra arguments after option hashref in $ptype\n" if @args;
                            %opts = ( %opts, %$item );
                            last;
                        }
                        if ( !ref($item) && defined($item) && $PREREQ_OPT_KEYS{$item} ) {
                            die "Option '$item' in $ptype expects a value\n" unless @args;
                            $opts{$item} = shift @args;
                            die "Odd number of option arguments in $ptype\n" unless @args % 2 == 0;
                            while ( @args >= 2 ) {
                                my ( $k, $v ) = ( shift @args, shift @args );
                                $opts{$k} = $v;
                            }
                            last;
                        }
                        push @specs, $item;
                    }
                    for my $s (@specs) {
                        my %ov;
                        $ov{opts}    = $opts{configs} // $opts{opts} if defined( $opts{configs} ) || defined( $opts{opts} );
                        $ov{with}    = $opts{with}                   if defined $opts{with};
                        $ov{without} = $opts{without}                if defined $opts{without};
                        $ov{version} = $opts{version}                if defined $opts{version};
                        my $parsed = $s isa Xeno::Spec ? ( %ov ? $s->with_overrides(%ov) : $s ) : Xeno::Spec->parse( $s, %ov );
                        push @{ $CURRENT_DEF->{prereqs} },
                            { type => $ptype, spec => $parsed, when => $opts{when}, private => ( $opts{private} ? true : false ) };
                    }
                };
            };
            my $requires      = $make_dep_adder->('requires');
            my $requires_tool = $make_dep_adder->('requires_tool');
            my $recommends    = $make_dep_adder->('recommends');
            my $conflicts     = $make_dep_adder->('conflicts');
            *{"${pkg}::add_deps"}       = $requires;
            *{"${pkg}::add_tool_deps"}  = $requires_tool;
            *{"${pkg}::add_recommends"} = $recommends;
            *{"${pkg}::add_conflicts"}  = $conflicts;
            my $add_extsources = sub (@args) {
                my $when;
                if ( @args >= 2 && defined( $args[-2] ) && !ref( $args[-2] ) && $args[-2] eq 'when' ) {
                    $when = pop @args;
                    pop @args;
                }
                for my $raw (@args) {
                    my $spec = $raw isa Xeno::Spec ? $raw : Xeno::Spec->parse($raw);
                    die "add_extsources entry '$raw' must specify a provider:: prefix\n" unless $spec->has_provider;
                    push @{ $CURRENT_DEF->{extsources} }, { spec => $spec, when => $when };
                }
            };
            *{"${pkg}::add_extsources"} = $add_extsources;
            my $patch_cb = sub ( $ver_pat, @args ) {
                die "Patch version pattern must be non-empty\n" unless defined $ver_pat && $ver_pat =~ /\S/;
                my %opts;
                if ( @args && ref( $args[-1] ) eq 'HASH' && !grep { exists $args[-1]{$_} } qw[path url content] ) {
                    %opts = %{ pop @args };
                }
                my %known = map { $_ => 1 } qw[strip when reverse sha256 format archive subdir];
                while ( @args >= 2 && defined $args[-2] && !ref( $args[-2] ) && $known{ $args[-2] } ) {
                    my $value = pop @args;
                    my $key   = pop @args;
                    $opts{$key} = $value;
                }
                my $constraint = ( $ver_pat eq '*' ) ? undef : Xeno::Version::Constraint->parse($ver_pat);
                my @specs      = _patch_specs_from(@args);
                die "Patch directive for '$ver_pat' has no patch entries\n" unless @specs;
                for my $p (@specs) {
                    $p->{strip} //= $opts{strip} // 1;
                    $p->{when}  //= $opts{when};
                    $p->{subdir} = $opts{subdir} if !defined $p->{subdir} && defined $opts{subdir};
                    for my $flag (qw[reverse archive format]) {
                        $p->{$flag} = $opts{$flag} if !exists $p->{$flag} && defined $opts{$flag};
                    }
                    $p->{sha256} //= $opts{sha256} if defined $opts{sha256};
                    die "Patch entry requires 'url', 'path', or 'content'\n"
                        unless defined( $p->{url} ) || defined( $p->{path} ) || defined( $p->{content} );
                    push @{ $CURRENT_DEF->{patches} }, { ver_pattern => $ver_pat, constraint => $constraint, spec => $p };
                }
            };
            *{"${pkg}::add_patches"} = $patch_cb;
            my $component = sub ( $cname, %spec ) {
                die "Component name must match [A-Za-z0-9._+-]+\n" unless defined $cname && $cname =~ /\A[A-Za-z0-9._+-]+\z/;
                push @{ $CURRENT_DEF->{component_order} }, $cname unless exists $CURRENT_DEF->{components}{$cname};
                $CURRENT_DEF->{components}{$cname} = {
                    name         => $cname,
                    links        => ( $spec{links}        ? [ $spec{links}->@* ]        : [] ),
                    defines      => ( $spec{defines}      ? [ $spec{defines}->@* ]      : [] ),
                    include_dirs => ( $spec{include_dirs} ? [ $spec{include_dirs}->@* ] : [] ),
                    lib_dirs     => ( $spec{lib_dirs}     ? [ $spec{lib_dirs}->@* ]     : [] ),
                    frameworks   => ( $spec{frameworks}   ? [ $spec{frameworks}->@* ]   : [] ),
                    requires     => ( $spec{requires}     ? [ $spec{requires}->@* ]     : [] ),
                    desc         => $spec{desc} // $spec{description}
                };
            };
            *{"${pkg}::add_component"}      = $component;
            *{"${pkg}::add_components"}     = $component;
            *{"${pkg}::default_components"} = sub (@names) { $CURRENT_DEF->{default_components} = [@names] };
            for my $meta_list (qw[cmake_args syslinks frameworks]) {
                my $adder = sub (@args) {
                    my $when;
                    if ( @args >= 2 && defined( $args[-2] ) && !ref( $args[-2] ) && $args[-2] eq 'when' ) {
                        $when = pop @args;
                        pop @args;
                    }
                    push @{ $CURRENT_DEF->{$meta_list} }, { items => \@args, when => $when };
                };
                my $primary = $meta_list eq 'cmake_args' ? 'add_cmake_args' : "add_$meta_list";
                *{"${pkg}::$primary"} = $adder;
            }
            *{"${pkg}::on_load"}      = sub ($cb) { push @{ $CURRENT_DEF->{on_load} }, $cb };
            *{"${pkg}::on_prepare"}   = sub ($cb) { $CURRENT_DEF->{prepare_hook}   = $cb };
            *{"${pkg}::on_configure"} = sub ($cb) { $CURRENT_DEF->{configure_hook} = $cb };
            *{"${pkg}::on_install"}   = sub ($cb) { $CURRENT_DEF->{build_hook}     = $cb };
            *{"${pkg}::on_test"}      = sub ($cb) { $CURRENT_DEF->{test_hook}      = $cb };
        }
        local $CURRENT_DEF = $def;
        ( my $esc_path = $path ) =~ s/(["\\])/\\$1/g;
        my $wrapped = "package $pkg;\nuse v5.40;\nuse experimental qw[builtin];\n#line 1 \"$esc_path\"\n$src\n;1;\n";
        my $ok      = eval $wrapped;
        die "Failed to load recipe '$path': $@" unless $ok;
        return $class->new(
            name               => $def->{name},
            description        => $def->{description},
            homepage           => $def->{homepage},
            license            => $def->{license},
            authors            => ( $def->{authors} // [] ),
            kind               => $def->{kind},
            github             => $def->{github},
            git_url            => $def->{git_url},
            driver             => $def->{driver},
            driver_args        => $def->{driver_args},
            file_path          => $path,
            recipe_hash        => $hash,
            options_spec       => $def->{options},
            versions_spec      => $def->{versions},
            version_order      => $def->{version_order},
            url_aliases        => $def->{url_aliases},
            url_alias_order    => $def->{url_alias_order},
            prereqs_spec       => $def->{prereqs},
            extsources_spec    => $def->{extsources},
            patches_spec       => $def->{patches},
            components_spec    => $def->{components},
            component_order    => $def->{component_order},
            default_components => $def->{default_components},
            cmake_args_spec    => $def->{cmake_args},
            syslinks_spec      => $def->{syslinks},
            frameworks_spec    => $def->{frameworks},
            on_load_hooks      => $def->{on_load},
            prepare_hook       => $def->{prepare_hook},
            configure_hook     => $def->{configure_hook},
            build_hook         => $def->{build_hook},
            test_hook          => $def->{test_hook}
        );
    }

    method authors () {
        return () unless defined $authors && ref($authors) eq 'ARRAY';
        return $authors->@*;
    }
    method options_spec ()        { +{ $options_spec->%* } }
    method available_versions ()  { $version_order->@* }
    method declared_versions ()   { $version_order->@* }
    method declared_components () { $component_order->@* }
    method default_components ()  { $default_components->@* }

    method components_spec () {
        +{ map { $_ => +{ $components_spec->{$_}->%* } } $component_order->@* };
    }
    method has_components () { scalar( $component_order->@* ) > 0 }

    method urls () {
        my @all;
        for my $al ( $url_alias_order->@* ) {
            push @all, ( $url_aliases->{$al} // [] )->@*;
        }
        return @all;
    }

    method urls_for ( $alias = 'default' ) {
        return ( $url_aliases->{$alias} // [] )->@* if exists $url_aliases->{$alias};
        return $self->urls                          if $alias eq 'default' || $alias eq 'archive';
        return ();
    }

    method matching_versions ( $constraint = undef ) {
        my @avail = $self->available_versions;
        return () unless @avail;
        if ( !defined $constraint ) {
            my $any     = Xeno::Version::Constraint->parse('*');
            my @matched = map {"$_"} grep { $any->satisfies($_) } @avail;
            @matched = @avail unless @matched;
            return sort {
                ( eval { Xeno::Version::compare( $b, $a ) } // 0 )
            } @matched;
        }
        my $c = $constraint isa Xeno::Version::Constraint ? $constraint : Xeno::Version::Constraint->parse($constraint);
        return ( '#' . $c->git_ref ) if $c->is_ref;
        my @matched = map {"$_"} grep {
            eval { $c->satisfies($_) }
        } @avail;
        return sort {
            ( eval { Xeno::Version::compare( $b, $a ) } // 0 )
        } @matched;
    }

    method select_version ( $constraint = undef ) {
        my @matched = $self->matching_versions($constraint);
        return $matched[0];
    }

    method coerce_options ( $user_opts = {}, $abi = undef, $host_abi = undef ) {
        die "coerce_options() expects a HASH ref\n" unless ref($user_opts) eq 'HASH';
        my ( %coerced, %explicit );
        my $tmp_ctx;
        for my ( $k, $meta )( $options_spec->%* ) {
            next unless exists $meta->{default};
            my $t = $meta->{type};
            my $d = $meta->{default};
            if ( ref($d) eq 'CODE' ) {
                $tmp_ctx //= Xeno::Recipe::Context->new( recipe => $self, abi => $abi // Xeno::ABI->host_abi,
                    host_abi => $host_abi // Xeno::ABI->host_abi );
                $d = $d->($tmp_ctx);
            }
            $coerced{$k} = !defined($d) ? undef : $t eq 'bool' ? coerce_bool( $d, $k ) : $t eq 'tristate' ? coerce_tristate( $d, $k ) : $d;
        }
        for my ( $k, $v )( $user_opts->%* ) {
            if ( !exists $options_spec->{$k} ) {
                if ( $k eq 'build_type' || $k eq 'mode' ) {
                    $coerced{$k}  = "$v";
                    $explicit{$k} = true;
                    next;
                }
                if ( $k eq 'shared' ) {
                    $coerced{$k}  = coerce_bool( $v, $k );
                    $explicit{$k} = true;
                    next;
                }
                die "Unknown option '$k' for recipe '$name'\n";
            }
            my $meta = $options_spec->{$k};
            my $t    = $meta->{type};
            if ( $t eq 'bool' ) {
                $coerced{$k} = coerce_bool( $v, $k );
            }
            elsif ( $t eq 'tristate' ) {
                $coerced{$k} = coerce_tristate( $v, $k );
            }
            elsif ( $t eq 'enum' ) {
                my @allowed = ( $meta->{values} // [] )->@*;
                die "Invalid value '$v' for enum option '$k' (allowed: " . join( ', ', @allowed ) . ")\n" unless grep { "$_" eq "$v" } @allowed;
                $coerced{$k} = "$v";
            }
            else {
                $coerced{$k} = $v;
            }
            $explicit{$k} = true;
        }
        return ( \%coerced, \%explicit );
    }

    method _expand_source_entry ( $entry, $ver, $ctx, $alias = 'default' ) {
        if ( ref($entry) eq 'CODE' ) {
            my $res = $entry->($ctx);
            return () unless defined $res;
            return
                ref($res) eq 'ARRAY' ?
                map { $self->_expand_source_entry( $_, $ver, $ctx, $alias ) } @$res :
                $self->_expand_source_entry( $res, $ver, $ctx, $alias );
        }
        if ( !ref($entry) && defined($entry) && $entry =~ /\S/ ) {
            my @templates = $self->urls_for($alias);
            if ( !@templates && $alias eq 'github' && defined($github) && $github ne '' ) {
                @templates = ("https://github.com/$github.git");
            }
            if ( !@templates && $alias eq 'default' ) {
                @templates = $self->urls_for('archive');
                if ( !@templates ) {
                    my @all     = $self->urls;
                    my @non_git = grep { !looks_like_git_url($_) } @all;
                    @templates = @non_git ? @non_git : @all;
                }
            }
            die "Version '$ver' (alias '$alias') in recipe '$name' has no matching urls(...)\n" unless @templates;
            my @expanded = map {s/\$\((?:version|ver)\)/$ver/gr} @templates;
            if ( $alias eq 'github' || $alias eq 'git' || looks_like_git_url( $expanded[0] ) ) {
                return { git_url => $expanded[0], ref => $entry };
            }
            return ( map { +{ url => $_, sha256 => $entry, strip_components => 1 } } @expanded );
        }
        return () unless ref($entry) eq 'HASH' && keys %$entry;
        my $out = {%$entry};
        if ( defined $github && $github ne '' ) {
            if ( defined $out->{github_release} ) {
                my $tag   = ( $out->{release_tag} // $out->{tag} // $ver ) =~ s/\$\((?:version|ver)\)/$ver/gr;
                my $asset = delete $out->{github_release};
                $asset =~ s/\$\((?:version|ver)\)/$ver/g;
                $out->{url} //= "https://github.com/$github/releases/download/$tag/$asset";
            }
            elsif ( defined $out->{github_archive} ) {
                my $tag = ( delete $out->{github_archive} ) =~ s/\$\((?:version|ver)\)/$ver/gr;
                $out->{url} //= "https://github.com/$github/archive/refs/tags/$tag.tar.gz";
            }
            elsif ( defined $out->{release} && !defined $out->{url} ) {
                my $tag   = ( $out->{tag} // "v$ver" ) =~ s/\$\((?:version|ver)\)/$ver/gr;
                my $asset = $out->{release};
                $asset =~ s/\$\((?:version|ver)\)/$ver/g;
                $out->{url} = "https://github.com/$github/releases/download/$tag/$asset";
            }
        }
        $out->{git_url} //= $git_url if !defined $out->{url} && defined $out->{tag} && defined $git_url;
        return $out;
    }

    method resolve_sources ( $ver, $ctx ) {
        if ( defined $ver && $ver =~ /\A#(.+)\z/ ) {
            my $ref  = $1;
            my $gurl = $git_url // die "Recipe '$name' has no git_url for ref '#$ref'\n";
            return [ { git_url => $gurl, ref => $ref } ];
        }
        my $bucket = $versions_spec->{$ver};
        return [] unless defined $bucket;
        if ( ref($bucket) eq 'HASH' && exists $bucket->{entries} && exists $bucket->{order} ) {
            my @out;
            for my $al ( $bucket->{order}->@* ) {
                my $raw  = $bucket->{entries}{$al};
                my @list = ref($raw) eq 'ARRAY' ? @$raw : ($raw);
                push @out, map { $self->_expand_source_entry( $_, $ver, $ctx, $al ) } @list;
            }
            return \@out;
        }
        my @list = ref($bucket) eq 'ARRAY' ? @$bucket : ($bucket);
        return [ map { $self->_expand_source_entry( $_, $ver, $ctx ) } @list ];
    }

    method resolve_extsources ( $target_abi = undef, %opts ) {
        my $abi      = $target_abi     // Xeno::ABI->host_abi;
        my $host_abi = $opts{host_abi} // Xeno::ABI->host_abi;
        my ( $coerced, $explicit ) = $self->coerce_options( $opts{options} // {}, $abi, $host_abi );
        my $ctx
            = Xeno::Recipe::Context->new( recipe => $self, abi => $abi, host_abi => $host_abi, options => $coerced, explicit_options => $explicit );
        my @out;
        for my $entry ( $extsources_spec->@* ) {
            next unless eval_when( $entry->{when}, $ctx );
            push @out, $entry->{spec};
        }
        return @out;
    }

    method resolve_patches ( $ver, $ctx ) {
        my @out;
        my $base_dir = defined($file_path) ? dirname($file_path) : undef;
        for my $pe ( $patches_spec->@* ) {
            if ( defined $pe->{constraint} ) {
                next unless $ver !~ /\A#/ && $pe->{constraint}->satisfies($ver);
            }
            next unless eval_when( $pe->{spec}{when}, $ctx );
            my %ps = $pe->{spec}->%*;
            delete $ps{when};
            if ( defined $ps{path} ) {
                my $path = $ps{path};
                if ( defined $base_dir && !File::Spec->file_name_is_absolute($path) ) {
                    $path = File::Spec->catfile( $base_dir, $path );
                }
                $path = File::Spec->canonpath($path);
                if ( $path =~ /[*?\[]/ ) {
                    my @matches = sort grep { -e $_ } map { File::Spec->canonpath($_) } bsd_glob($path);
                    for my $match (@matches) {
                        my %copy = %ps;
                        $copy{path} = $match;
                        _finalize_patch_meta( \%copy );
                        push @out, \%copy;
                    }
                    next;
                }
                $ps{path} = $path;
            }
            _finalize_patch_meta( \%ps );
            push @out, \%ps;
        }
        return \@out;
    }

    method _eval_meta_list ( $spec_list, $ctx ) {
        my @out;
        for my $entry (@$spec_list) {
            next unless eval_when( $entry->{when}, $ctx );
            for my $item ( $entry->{items}->@* ) {
                if ( ref($item) eq 'CODE' ) {
                    for my $r ( $item->($ctx) ) {
                        push @out, ( ref($r) eq 'ARRAY' ? $r->@* : ( defined($r) ? ($r) : () ) );
                    }
                }
                elsif ( ref($item) eq 'ARRAY' ) {
                    push @out, $item->@*;
                }
                elsif ( defined $item ) {
                    push @out, $item;
                }
            }
        }
        return \@out;
    }

    method evaluate ( $target_abi, %opts ) {
        my $abi      = $target_abi     // Xeno::ABI->host_abi;
        my $host_abi = $opts{host_abi} // Xeno::ABI->host_abi;
        my $ver      = $opts{version}  // $self->select_version( $opts{constraint} );
        # Allow evaluation to proceed with a synthetic version when none are declared.
        $ver //= '0.0.0' if !defined($ver) && !$version_order->@*;
        die "No matching version found in recipe '$name'\n" unless defined $ver;
        my ( $coerced, $explicit ) = $self->coerce_options( $opts{options} // {}, $abi, $host_abi );
        my $ctx = Xeno::Recipe::Context->new(
            recipe           => $self,
            abi              => $abi,
            host_abi         => $host_abi,
            version          => $ver,
            options          => $coerced,
            explicit_options => $explicit
        );
        $_->($ctx) for $on_load_hooks->@*;
        my $sources = $self->resolve_sources( $ver, $ctx );
        $ctx->set_source( $sources->[0] ) if $sources->@*;

        for my $pr ( $prereqs_spec->@* ) {
            next unless eval_when( $pr->{when}, $ctx );
            my $t = $pr->{type};
            if    ( $t eq 'requires' )      { $ctx->add_requires( $pr->{spec}, ( $pr->{private} ? ( private => true ) : () ) ) }
            elsif ( $t eq 'requires_tool' ) { $ctx->add_requires_tool( $pr->{spec} ) }
            elsif ( $t eq 'recommends' )    { $ctx->add_recommends( $pr->{spec} ) }
            elsif ( $t eq 'conflicts' )     { $ctx->add_conflicts( $pr->{spec} ) }
        }
        my $patches  = $self->resolve_patches( $ver, $ctx );
        my $eff_hash = $recipe_hash // '';
        if ( $patches->@* ) {
            my @ids = map {
                join( ':',
                    defined $_->{sha256} ? $_->{sha256} : defined $_->{url} ? "url:$_->{url}" : defined $_->{path} ? "path:$_->{path}" : '',
                    ( $_->{reverse} ? 'reverse' : 'forward' ),
                    ( $_->{strip}  // 1 ),
                    ( $_->{subdir} // '' ) )
            } $patches->@*;
            $eff_hash = sha256_hex( join( "\n", $eff_hash, @ids ) );
        }
        my $eff_driver   = ( $sources->@* && ref( $sources->[0] ) eq 'HASH' && defined $sources->[0]{driver} ) ? $sources->[0]{driver} : $driver;
        my $cmake_args   = $self->_eval_meta_list( $cmake_args_spec, $ctx );
        my $syslinks     = $self->_eval_meta_list( $syslinks_spec,   $ctx );
        my $frameworks   = $self->_eval_meta_list( $frameworks_spec, $ctx );
        my @all_libs     = ( $ctx->libs, @$syslinks, $ctx->syslinks );
        my @all_fw       = ( $ctx->frameworks, @$frameworks );
        my $eff_drv_args = @$cmake_args ? [ ( ref($driver_args) eq 'ARRAY' ? @$driver_args : () ), @$cmake_args ] : $driver_args;
        my @exts         = map { $_->{spec} } grep { eval_when( $_->{when}, $ctx ) } $extsources_spec->@*;
        return {
            recipe             => $self,
            context            => $ctx,
            version            => $ver,
            authors            => [ $self->authors ],
            recipe_hash        => $eff_hash,
            driver             => $eff_driver,
            driver_args        => $eff_drv_args,
            sources            => $sources,
            patches            => $patches,
            extsources         => \@exts,
            options            => $ctx->options,
            explicit_options   => $ctx->explicit_options,
            requires           => [ $ctx->requires ],
            requires_tool      => [ $ctx->requires_tool ],
            recommends         => [ $ctx->recommends ],
            conflicts          => [ $ctx->conflicts ],
            private_deps       => $ctx->private_deps,
            policies           => $ctx->policies,
            cflags             => [ $ctx->cflags ],
            cxxflags           => [ $ctx->cxxflags ],
            defines            => [ $ctx->defines ],
            ldflags            => [ $ctx->ldflags ],
            frameworks         => \@all_fw,
            libs               => \@all_libs,
            explicit_libs      => [ $ctx->libs ],
            syslinks           => [ @$syslinks, $ctx->syslinks ],
            env                => $ctx->receipt_env,
            components         => $self->components_spec,
            default_components => [ $self->default_components ]
        };
    }
};
#
1;
