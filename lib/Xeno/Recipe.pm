use v5.40;
use experimental qw[class builtin];
#
class Xeno::Recipe v0.0.1 {
    use Digest::SHA qw[sha256_hex];
    use File::Basename qw[basename];
    use File::Spec;
    use Xeno::ABI;
    use Xeno::Fetch;
    use Xeno::Recipe::Context;
    use Xeno::Util;
    use Xeno::Version::Constraint;
    #
    field $name          : param : reader;
    field $description   : param : reader = '';
    field $homepage      : param : reader = undef;
    field $license       : param : reader = undef;
    field $kind          : param : reader = 'library';
    field $github        : param : reader = undef;
    field $git_url       : param : reader = undef;
    field $driver        : param : reader = undef;
    field $driver_args   : param : reader = undef;
    field $file_path     : param : reader = undef;
    field $recipe_hash   : param : reader = undef;
    field $options_spec  : param = {};
    field $versions_spec : param = {};
    field $version_order : param = [];
    field $prereqs_spec  : param = [];
    field $on_load_hooks : param = [];
    field $build_hook    : param : reader = undef;
    field $test_hook     : param : reader = undef;
    #
    my $EVAL_SEQ = 0;
    our $CURRENT_DEF;
    my %VALID_KINDS     = map { $_ => true } qw[library header_only binary toolchain meta];
    my %VALID_OPT_TYPES = map { $_ => true } qw[bool tristate enum path string];
    ADJUST {
        die "Recipe 'name' must be a non-empty string\n" unless defined $name && $name =~ /\S/;
        die "Invalid recipe kind '$kind'\n"              unless defined $kind && $VALID_KINDS{$kind};
        if ( defined $github && $github ne '' ) {
            $homepage //= "https://github.com/$github";
            $git_url  //= "https://github.com/$github.git";
        }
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
        die "Invalid 'when' predicate (expected CODE or HASH ref)\n" unless ref($pred) eq 'HASH';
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
        if ( my $opts = $pred->{option} // $pred->{options} ) {
            for my ( $k, $want )( $opts->%* ) {
                my $got = $ctx->option($k);
                return false if !defined($got) || "$got" ne "$want";
            }
        }
        return true;
    }

    sub shard_for ( $class, $pkg_name ) {
        die "Package name must be non-empty\n" unless defined $pkg_name && $pkg_name =~ /\S/;
        my $clean = trim($pkg_name);
        die "Unsafe package name '$pkg_name'\n" if $clean =~ /(?:\.\.|[\\\/]|\0)/;
        my $ch = lc substr( $clean, 0, 1 );
        return $ch =~ /\A[a-z0-9]\z/ ? $ch : '_';
    }

    sub default_repo_dir ($class) {
        if ( defined $ENV{XENO_CACHE} && $ENV{XENO_CACHE} ne '' ) {
            return File::Spec->catdir( $ENV{XENO_CACHE}, 'repos', 'default' );
        }
        if ( Xeno::Util::is_windows_os($^O) ) {
            my $base = $ENV{LOCALAPPDATA} // $ENV{USERPROFILE};
            return
                defined($base) &&
                $base ne '' ? File::Spec->catdir( $base, 'xeno', 'cache', 'repos', 'default' ) :
                File::Spec->catdir( File::Spec->tmpdir, 'xeno', 'repos', 'default' );
        }
        my $xdg = $ENV{XDG_CACHE_HOME};
        return
            defined($xdg) &&
            $xdg ne '' ? File::Spec->catdir( $xdg, 'xeno', 'repos', 'default' ) :
            ( defined( $ENV{HOME} ) &&
                $ENV{HOME} ne '' ? File::Spec->catdir( $ENV{HOME}, '.cache', 'xeno', 'repos', 'default' ) :
                File::Spec->catdir( File::Spec->tmpdir, 'xeno', 'repos', 'default' ) );
    }

    sub sync_repo ( $class, %opts ) {
        my $url      = $opts{url}      // $ENV{XENO_REPO_URL} // 'https://github.com/sanko/xeno-recipes.git';
        my $repo_dir = $opts{repo_dir} // $class->default_repo_dir;
        my $fetcher  = $opts{fetcher}  // Xeno::Fetch->new;
        if ( -d File::Spec->catdir( $repo_dir, '.git' ) ) {
            $fetcher->run_git( $repo_dir, 'pull', '--ff-only', '--quiet' );
        }
        else {
            $fetcher->checkout_git( $url, $repo_dir, depth => 1 );
        }
        return $repo_dir;
    }

    sub find_recipe ( $class, $pkg_name, %opts ) {
        my $shard = $class->shard_for($pkg_name);
        my @candidates;
        if ( $opts{dist} ) {
            my @dist_roots = $opts{dist_dirs} ? $opts{dist_dirs}->@* : grep { defined $_ && $_ ne '' } ( $ENV{XENO_DIST_DIR}, '.' );
            for my $root (@dist_roots) {
                for my $base ( File::Spec->catdir( $root, 'recipes' ), File::Spec->catdir( $root, 'share', 'recipes' ) ) {
                    push @candidates, File::Spec->catfile( $base, $shard, "$pkg_name.pl" ), File::Spec->catfile( $base, "$pkg_name.pl" );
                }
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
            for my $dir (@local_dirs) {
                push @candidates, File::Spec->catfile( $dir, $shard, "$pkg_name.pl" ), File::Spec->catfile( $dir, "$pkg_name.pl" );
            }
            my $repo_dir = $opts{repo_dir} // $class->default_repo_dir;
            push @candidates, File::Spec->catfile( $repo_dir, 'recipes', $shard, "$pkg_name.pl" ) if defined $repo_dir && $repo_dir ne '';
        }
        for my $p (@candidates) {
            return $p if -f $p;
        }
        return undef;
    }

    sub load_file ( $class, $path ) {
        die "Recipe file '$path' does not exist\n" unless defined $path && -f $path;
        my $bytes          = Xeno::Util::read_bytes($path);
        my $hash           = sha256_hex($bytes);
        my $src            = Xeno::Util::read_text($path);
        my ($default_name) = basename($path) =~ /\A(.+?)(?:\.pl)?\z/;
        my $def            = {
            name          => $default_name,
            description   => '',
            kind          => 'library',
            options       => {},
            versions      => {},
            version_order => [],
            prereqs       => [],
            on_load       => []
        };
        my $seq = ++$EVAL_SEQ;
        my $pkg = "Xeno::Recipe::_Eval::R$seq";
        {
            no strict 'refs';
            *{"${pkg}::name"}        = sub ($v) { $CURRENT_DEF->{name}        = $v };
            *{"${pkg}::description"} = sub ($v) { $CURRENT_DEF->{description} = $v };
            *{"${pkg}::homepage"}    = sub ($v) { $CURRENT_DEF->{homepage}    = $v };
            *{"${pkg}::license"}     = sub ($v) { $CURRENT_DEF->{license}     = $v };
            *{"${pkg}::kind"}        = sub ($v) { $CURRENT_DEF->{kind}        = $v };
            *{"${pkg}::github"}      = sub ($v) { $CURRENT_DEF->{github}      = $v };
            *{"${pkg}::git_url"}     = sub ($v) { $CURRENT_DEF->{git_url}     = $v };
            *{"${pkg}::driver"}      = sub ( $d, @args ) {
                $CURRENT_DEF->{driver}      = $d;
                $CURRENT_DEF->{driver_args} = @args == 1 ? $args[0] : \@args if @args;
            };
            *{"${pkg}::option"} = sub ( $opt_name, $spec = {} ) {
                my $norm = ref($spec) eq 'HASH' ? {%$spec} : { type => builtin::is_bool($spec) ? 'bool' : 'string', default => $spec };
                $norm->{type} //= builtin::is_bool( $norm->{default} ) ? 'bool' : 'string';
                die "Invalid option type '$norm->{type}' for '$opt_name'\n" unless $VALID_OPT_TYPES{ $norm->{type} };
                $CURRENT_DEF->{options}{$opt_name} = $norm;
            };
            *{"${pkg}::version"} = sub ( $ver, $src_spec ) {
                push @{ $CURRENT_DEF->{version_order} }, $ver unless exists $CURRENT_DEF->{versions}{$ver};
                $CURRENT_DEF->{versions}{$ver} = $src_spec;
            };
            for my $ptype (qw[requires requires_tool recommends conflicts]) {
                *{"${pkg}::$ptype"} = sub ( $spec, %opts ) {
                    push @{ $CURRENT_DEF->{prereqs} }, { type => $ptype, spec => $spec, when => $opts{when} };
                };
            }
            *{"${pkg}::on_load"}    = sub ($cb) { push @{ $CURRENT_DEF->{on_load} }, $cb };
            *{"${pkg}::build"}      = sub ($cb) { $CURRENT_DEF->{build_hook} = $cb };
            *{"${pkg}::test"}       = sub ($cb) { $CURRENT_DEF->{test_hook}  = $cb };
            *{"${pkg}::on_install"} = *{"${pkg}::build"};
            *{"${pkg}::on_test"}    = *{"${pkg}::test"};
        }
        local $CURRENT_DEF = $def;
        ( my $esc_path = $path ) =~ s/(["\\])/\\$1/g;
        my $wrapped = "package $pkg;\nuse v5.40;\nuse experimental qw[builtin];\n#line 1 \"$esc_path\"\n$src\n;1;\n";
        my $ok      = eval $wrapped;
        die "Failed to load recipe '$path': $@" unless $ok;
        return $class->new(
            name          => $def->{name},
            description   => $def->{description},
            homepage      => $def->{homepage},
            license       => $def->{license},
            kind          => $def->{kind},
            github        => $def->{github},
            git_url       => $def->{git_url},
            driver        => $def->{driver},
            driver_args   => $def->{driver_args},
            file_path     => $path,
            recipe_hash   => $hash,
            options_spec  => $def->{options},
            versions_spec => $def->{versions},
            version_order => $def->{version_order},
            prereqs_spec  => $def->{prereqs},
            on_load_hooks => $def->{on_load},
            build_hook    => $def->{build_hook},
            test_hook     => $def->{test_hook}
        );
    }
    method options_spec ()       { +{ $options_spec->%* } }
    method available_versions () { $version_order->@* }

    method select_version ( $constraint = undef ) {
        my @avail = $self->available_versions;
        return undef unless @avail;
        if ( !defined $constraint ) {
            my $any  = Xeno::Version::Constraint->parse('*');
            my $best = $any->select_best(@avail);
            return defined $best ? "$best" : $avail[0];
        }
        my $c = $constraint isa Xeno::Version::Constraint ? $constraint : Xeno::Version::Constraint->parse($constraint);
        return '#' . $c->git_ref if $c->is_ref;
        my $best = $c->select_best(@avail);
        return defined $best ? "$best" : undef;
    }

    method coerce_options ( $user_opts = {} ) {
        die "coerce_options() expects a HASH ref\n" unless ref($user_opts) eq 'HASH';
        my ( %coerced, %explicit );
        for my ( $k, $meta )( $options_spec->%* ) {
            next unless exists $meta->{default};
            my $t = $meta->{type};
            my $d = $meta->{default};
            $coerced{$k} = !defined($d) ? undef : $t eq 'bool' ? coerce_bool( $d, $k ) : $t eq 'tristate' ? coerce_tristate( $d, $k ) : $d;
        }
        for my ( $k, $v )( $user_opts->%* ) {
            die "Unknown option '$k' for recipe '$name'\n" unless exists $options_spec->{$k};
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

    method _expand_source_entry ( $entry, $ver, $ctx ) {
        if ( ref($entry) eq 'CODE' ) {
            my $res = $entry->($ctx);
            return () unless defined $res;
            return
                ref($res) eq 'ARRAY' ? map { $self->_expand_source_entry( $_, $ver, $ctx ) } @$res : $self->_expand_source_entry( $res, $ver, $ctx );
        }
        return () unless ref($entry) eq 'HASH';
        my $out = {%$entry};
        if ( defined $github && $github ne '' ) {
            if ( defined $out->{github_release} ) {
                my $tag   = $out->{release_tag} // $ver;
                my $asset = delete $out->{github_release};
                $out->{url} //= "https://github.com/$github/releases/download/$tag/$asset";
            }
            elsif ( defined $out->{github_archive} ) {
                my $tag = delete $out->{github_archive};
                $out->{url} //= "https://github.com/$github/archive/refs/tags/$tag.tar.gz";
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
        my $raw = $versions_spec->{$ver};
        return [] unless defined $raw;
        my @list = ref($raw) eq 'ARRAY' ? @$raw : ($raw);
        return [ map { $self->_expand_source_entry( $_, $ver, $ctx ) } @list ];
    }

    method evaluate ( $target_abi, %opts ) {
        my $abi      = $target_abi     // Xeno::ABI->host_abi;
        my $host_abi = $opts{host_abi} // Xeno::ABI->host_abi;
        my $ver      = $opts{version}  // $self->select_version( $opts{constraint} );
        die "No matching version found in recipe '$name'\n" unless defined $ver;
        my ( $coerced, $explicit ) = $self->coerce_options( $opts{options} // {} );
        my $ctx
            = Xeno::Recipe::Context->new( abi => $abi, host_abi => $host_abi, version => $ver, options => $coerced, explicit_options => $explicit );
        for my $pr ( $prereqs_spec->@* ) {
            next unless eval_when( $pr->{when}, $ctx );
            my $t = $pr->{type};
            if    ( $t eq 'requires' )      { $ctx->add_requires( $pr->{spec} ) }
            elsif ( $t eq 'requires_tool' ) { $ctx->add_requires_tool( $pr->{spec} ) }
            elsif ( $t eq 'recommends' )    { $ctx->add_recommends( $pr->{spec} ) }
            elsif ( $t eq 'conflicts' )     { $ctx->add_conflicts( $pr->{spec} ) }
        }
        $_->($ctx) for $on_load_hooks->@*;
        my $sources = $self->resolve_sources( $ver, $ctx );
        return {
            recipe           => $self,
            context          => $ctx,
            version          => $ver,
            sources          => $sources,
            options          => $ctx->options,
            explicit_options => $ctx->explicit_options,
            requires         => [ $ctx->requires ],
            requires_tool    => [ $ctx->requires_tool ],
            recommends       => [ $ctx->recommends ],
            conflicts        => [ $ctx->conflicts ],
            cflags           => [ $ctx->cflags ],
            defines          => [ $ctx->defines ],
            ldflags          => [ $ctx->ldflags ],
            frameworks       => [ $ctx->frameworks ],
            libs             => [ $ctx->libs ]
        };
    }
};
#
1;
