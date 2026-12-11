use v5.40;
use experimental qw[class builtin];

class Xeno::Build {
    use Config         qw[%Config];
    use Digest::SHA    qw[sha256_hex];
    use File::Basename qw[basename dirname];
    use File::Find     ();
    use File::Path     qw[remove_tree];
    use File::Spec;
    use Xeno::ABI;
    use Xeno::Build::Context;
    use Xeno::Fetch;
    use Xeno::Patch;
    use Xeno::Receipt;
    use Xeno::Store;
    use Xeno::Util qw[:file detect_jobs find_in_env_path];
    #
    field $store              : param : reader = undef;
    field $fetcher            : param : reader = undef;
    field $jobs               : param : reader = undef;
    field $cmd_runner         : param = undef;
    field $provider_installer : param = undef;
    #
    ADJUST {
        $store   //= Xeno::Store->new;
        $fetcher //= Xeno::Fetch->new;
        $jobs    //= detect_jobs();
        die "Build 'store' must be a Xeno::Store\n"   unless $store isa Xeno::Store;
        die "Build 'fetcher' must be a Xeno::Fetch\n" unless $fetcher isa Xeno::Fetch;
    }

    method build_environment ( $abi, $dep_receipts, $tool_receipts ) {
        my %env = %ENV;
        my $os  = $abi->os;
        my $sep = $abi->is_windows ? ';' : $Config{path_sep};

        # Apply target library dependencies first (runtime/build search paths)
        for my $dep ( reverse @$dep_receipts ) {
            my $merged = $dep->build_env( \%env, os => $os, path_sep => $sep );
            %env = %$merged;
        }

        # Prepend host build tools onto PATH (using host OS path separator)
        my $host_sep  = Xeno::Util::is_windows_os($^O) ? ';' : $Config{path_sep};
        my @tool_bins = map { $_->bin_dirs } @$tool_receipts;
        if (@tool_bins) {
            my @cur = defined( $env{PATH} ) && $env{PATH} ne '' ? split( /\Q$host_sep\E/, $env{PATH} ) : ();
            $env{PATH} = join( $host_sep, Xeno::Util::dedup_first( @tool_bins, @cur ) );
        }

        # Populate PKG_CONFIG_PATH and CMAKE_PREFIX_PATH with all target deps
        my @pc_dirs    = Xeno::Util::dedup_first( map { $_->pkgconfig_dirs } @$dep_receipts );
        my @cmake_dirs = Xeno::Util::dedup_first( ( map { $_->cmake_prefix_dirs } @$dep_receipts ), ( map { $_->prefix // () } @$dep_receipts ) );
        if (@pc_dirs) {
            my @cur = defined( $env{PKG_CONFIG_PATH} ) && $env{PKG_CONFIG_PATH} ne '' ? split( /\Q$sep\E/, $env{PKG_CONFIG_PATH} ) : ();
            $env{PKG_CONFIG_PATH} = join( $sep, Xeno::Util::dedup_first( @pc_dirs, @cur ) );
        }
        if (@cmake_dirs) {
            my @cur = defined( $env{CMAKE_PREFIX_PATH} ) && $env{CMAKE_PREFIX_PATH} ne '' ? split( /\Q$sep\E/, $env{CMAKE_PREFIX_PATH} ) : ();
            $env{CMAKE_PREFIX_PATH} = join( $sep, Xeno::Util::dedup_first( @cmake_dirs, @cur ) );
        }
        return \%env;
    }

    method unnest_destdir ($stage_dir) {
        my $has_top = -d "$stage_dir/include" || -d "$stage_dir/lib" || -d "$stage_dir/lib64" || -d "$stage_dir/bin";
        return if $has_top;
        for my $nested ( File::Spec->catdir( $stage_dir, 'usr', 'local' ), File::Spec->catdir( $stage_dir, 'usr' ) ) {
            next unless -d $nested;
            if ( -d "$nested/include" || -d "$nested/lib" || -d "$nested/lib64" || -d "$nested/bin" || -d "$nested/share" ) {
                merge_move_tree $nested, $stage_dir;
                remove_tree File::Spec->catdir( $stage_dir, 'usr' );
                last;
            }
        }
    }

    method fixup_apple_rpaths ( $ctx, $shared_libs ) {
        return unless $ctx->is_apple && @$shared_libs;
        my $tool = find_in_env_path( 'install_name_tool', $ctx->env, $ctx->host_abi ) // return;
        for my $dylib (@$shared_libs) {
            next unless -f $dylib && !-l $dylib;
            my $base = basename($dylib);
            $ctx->run( $tool, '-id', "\@rpath/$base", $dylib );
        }
    }

    method scan_stage ( $stage_dir, $abi, $kind = 'library' ) {
        my ( @bin_dirs, @inc_dirs, @lib_dirs, @pc_dirs, @cmake_dirs, @shared, @static, @lib_stems );
        my $bin = File::Spec->catdir( $stage_dir, 'bin' );
        push @bin_dirs, $bin if -d $bin;
        my $inc = File::Spec->catdir( $stage_dir, 'include' );
        push @inc_dirs, $inc if -d $inc;
        for my $lname (qw[lib lib64]) {
            my $ld = File::Spec->catdir( $stage_dir, $lname );
            next unless -d $ld;
            push @lib_dirs, $ld;
            my $pc = File::Spec->catdir( $ld, 'pkgconfig' );
            push @pc_dirs, $pc if -d $pc;
            my $cm = File::Spec->catdir( $ld, 'cmake' );
            push @cmake_dirs, $cm if -d $cm;
        }
        my $spc = File::Spec->catdir( $stage_dir, 'share', 'pkgconfig' );
        push @pc_dirs, $spc if -d $spc;
        my $scm = File::Spec->catdir( $stage_dir, 'share', 'cmake' );
        push @cmake_dirs, $scm if -d $scm;

        # Discover compiled library files & stem names
        for my $dir ( @lib_dirs, @bin_dirs ) {
            opendir( my $dh, $dir ) or next;
            my @files = sort readdir($dh);
            closedir($dh);
            for my $f (@files) {
                my $full = File::Spec->catfile( $dir, $f );
                next unless -f $full;
                if ( $abi->is_windows ) {
                    if ( $f =~ /\.dll\z/i ) {
                        push @shared, $full;
                    }
                    elsif ( $f =~ /\Alib(.+?)\.dll\.a\z/i ) {
                        push @shared,    $full;
                        push @lib_stems, $1;
                    }
                    elsif ( $f =~ /\Alib(.+?)\.a\z/i ) {
                        push @static,    $full;
                        push @lib_stems, $1;
                    }
                    elsif ( $f =~ /\A(.+?)\.lib\z/i ) {
                        push @static,    $full;
                        push @lib_stems, $1;
                    }
                }
                elsif ( $abi->is_apple ) {
                    if ( $f =~ /\Alib(.+?)(?:\.\d+)*\.dylib\z/ ) {
                        push @shared,    $full;
                        push @lib_stems, $1;
                    }
                    elsif ( $f =~ /\Alib(.+?)\.a\z/ ) {
                        push @static,    $full;
                        push @lib_stems, $1;
                    }
                }
                else {
                    if ( $f =~ /\Alib(.+?)\.so(?:\.\d+)*\z/ ) {
                        push @shared,    $full;
                        push @lib_stems, $1;
                    }
                    elsif ( $f =~ /\Alib(.+?)\.a\z/ ) {
                        push @static,    $full;
                        push @lib_stems, $1;
                    }
                }
            }
        }
        @lib_stems = () if $kind eq 'binary' || $kind eq 'toolchain' || $kind eq 'header_only';
        return {
            bin_dirs          => [ Xeno::Util::dedup_first(@bin_dirs) ],
            include_dirs      => [ Xeno::Util::dedup_first(@inc_dirs) ],
            lib_dirs          => [ Xeno::Util::dedup_first(@lib_dirs) ],
            pkgconfig_dirs    => [ Xeno::Util::dedup_first(@pc_dirs) ],
            cmake_prefix_dirs => [ Xeno::Util::dedup_first(@cmake_dirs) ],
            shared_libs       => [ Xeno::Util::dedup_first(@shared) ],
            static_libs       => [ Xeno::Util::dedup_last(@static) ],
            libs              => [ Xeno::Util::dedup_last(@lib_stems) ]
        };
    }

    method _eval_driver_args ( $args_spec, $ctx ) {
        return () unless defined $args_spec;
        if ( ref($args_spec) eq 'CODE' ) {
            my @res = $args_spec->($ctx);
            return map { ref($_) eq 'ARRAY' ? @$_ : $_ } grep {defined} @res;
        }
        return $args_spec->@* if ref($args_spec) eq 'ARRAY';
        return ($args_spec);
    }

    method run_driver ( $driver_name, $ctx, $driver_args = undef ) {
        my $d   = lc( $driver_name // 'custom' );
        my $abi = $ctx->abi;
        if ( $d eq 'archive' || $d eq 'binary' ) {
            if ( ref($driver_args) eq 'HASH' && ref( $driver_args->{files} ) eq 'HASH' ) {
                for my ( $rel_src, $rel_dst )( $driver_args->{files}->%* ) {
                    my $s = File::Spec->catfile( $ctx->src_dir,   $rel_src );
                    my $t = File::Spec->catfile( $ctx->stage_dir, $rel_dst );
                    Xeno::Util::ensure_parent_dir($t);
                    copy( $s, $t ) or die "archive driver failed copying '$s' to '$t': $!\n";
                }
            }
            else {
                copy_tree( $ctx->src_dir, $ctx->stage_dir );
            }
            return true;
        }
        if ( $d eq 'header_only' ) {
            my $sub_inc
                = ( ref($driver_args) eq 'HASH' && defined $driver_args->{include_dir} ) ?
                File::Spec->catdir( $ctx->src_dir, $driver_args->{include_dir} ) :
                File::Spec->catdir( $ctx->src_dir, 'include' );
            my $src_inc = -d $sub_inc ? $sub_inc : $ctx->src_dir;
            copy_tree $src_inc, File::Spec->catdir( $ctx->stage_dir, 'include' );
            return true;
        }
        if ( $d eq 'cmake' ) {
            my $build_type = $ctx->is_debug ? 'Debug' : 'Release';
            my @cfg        = (
                'cmake', '-S', $ctx->src_dir, '-B', $ctx->build_dir,
                "-DCMAKE_BUILD_TYPE=$build_type",
                '-DCMAKE_INSTALL_PREFIX=' . $ctx->stage_dir,
                '-DCMAKE_INSTALL_LIBDIR=lib', '-DBUILD_SHARED_LIBS=' . ( $ctx->is_shared ? 'ON' : 'OFF' )
            );
            if ( find_in_env_path( 'ninja', $ctx->env, $ctx->host_abi ) ) {
                push @cfg, '-G', 'Ninja';
            }
            elsif ( $abi->is_windows && !$abi->is_mingw ) {
                push @cfg, '-A', $abi->cmake_arch;
            }
            if ( $ctx->is_cross ) {
                push @cfg, '-DCMAKE_SYSTEM_NAME=' . $abi->cmake_system_name;
                push @cfg, '-DCMAKE_SYSTEM_PROCESSOR=' . $abi->cmake_arch unless $abi->is_windows && !$abi->is_mingw;
                push @cfg, '-DCMAKE_SYSROOT=' . $abi->sysroot if defined $abi->sysroot;
            }
            push @cfg, $self->_eval_driver_args( $driver_args, $ctx );
            $ctx->run(@cfg);
            $ctx->run( 'cmake', '--build', $ctx->build_dir, '--config', $build_type, '--parallel', $ctx->jobs );
            $ctx->run( 'cmake', '--install', $ctx->build_dir, '--config', $build_type );
            return true;
        }
        if ( $d eq 'meson' ) {
            my $build_type = $ctx->is_debug  ? 'debug'  : 'release';
            my $def_lib    = $ctx->is_shared ? 'shared' : 'static';
            my @cfg        = (
                'meson', 'setup', $ctx->build_dir, $ctx->src_dir, '--prefix=' . $ctx->stage_dir,
                '--libdir=lib', "--buildtype=$build_type", "--default-library=$def_lib", $self->_eval_driver_args( $driver_args, $ctx )
            );
            $ctx->run(@cfg);
            $ctx->run( 'meson', 'compile', '-C', $ctx->build_dir, '-j', $ctx->jobs );
            $ctx->run( 'meson', 'install', '-C', $ctx->build_dir );
            return true;
        }
        if ( $d eq 'autotools' ) {
            my $configure = File::Spec->catfile( $ctx->src_dir, 'configure' );
            my @cfg       = (
                $configure,
                '--prefix=' . $ctx->stage_dir,
                '--libdir=' . File::Spec->catdir( $ctx->stage_dir, 'lib' ),
                ( $ctx->is_shared ? ( '--enable-shared', '--disable-static' ) : ( '--disable-shared', '--enable-static' ) ),
                ( $ctx->is_cross  ? ( '--host=' . $abi->gnu_triple )          : () ),
                $self->_eval_driver_args( $driver_args, $ctx )
            );
            $ctx->run(@cfg);
            $ctx->run( 'make', '-j' . $ctx->jobs );
            $ctx->run( 'make', 'install' );
            return true;
        }
        if ( $d eq 'make' ) {
            my @extra = $self->_eval_driver_args( $driver_args, $ctx );
            $ctx->run_src( 'make', '-j' . $ctx->jobs, 'PREFIX=' . $ctx->stage_dir, @extra );
            $ctx->run_src( 'make', 'install',         'PREFIX=' . $ctx->stage_dir, @extra );
            return true;
        }
        if ( $d eq 'cargo' ) {
            my @cmd = ( 'cargo', 'install', '--path', $ctx->src_dir, '--root', $ctx->stage_dir, '--locked', '-j', $ctx->jobs );
            push @cmd, '--debug' if $ctx->is_debug;
            push @cmd, $self->_eval_driver_args( $driver_args, $ctx );
            $ctx->run(@cmd);
            return true;
        }
        if ( $d eq 'zig' ) {
            my $opt = $ctx->is_debug ? 'Debug' : 'ReleaseFast';
            my @cmd = ( 'zig', 'build', '--prefix', $ctx->stage_dir, "-Doptimize=$opt", $self->_eval_driver_args( $driver_args, $ctx ) );
            $ctx->run_src(@cmd);
            return true;
        }
        die "Unknown build driver '$driver_name'\n";
    }

    method _apply_source_subdir ( $src, $src_dir ) {
        return unless ref($src) eq 'HASH' && defined $src->{subdir} && $src->{subdir} ne '';
        my $sub = File::Spec->catdir( $src_dir, grep { $_ ne '' } split m{[/\\]+}, $src->{subdir} );
        return unless -d $sub;
        merge_move_tree( $sub, $src_dir );
        remove_tree($sub) if -d $sub;
        return;
    }

    method detect_driver ( $src_dir, $ctx = undef ) {
        return undef unless defined $src_dir && -d $src_dir;
        return 'cmake'     if -f File::Spec->catfile( $src_dir, 'CMakeLists.txt' );
        return 'meson'     if -f File::Spec->catfile( $src_dir, 'meson.build' );
        return 'cargo'     if -f File::Spec->catfile( $src_dir, 'Cargo.toml' );
        return 'zig'       if -f File::Spec->catfile( $src_dir, 'build.zig' );
        my $is_windows = $ctx ? $ctx->is_windows : Xeno::Util::is_windows_os($^O);
        if ( -f File::Spec->catfile( $src_dir, 'configure' ) && !$is_windows ) {
            return 'autotools';
        }
        # Makefile projects are common but ambiguous (install targets vary);
        # only auto-select when configure.ac/makefile.am isn't present as a hint? keep simple.
        if ( -f File::Spec->catfile( $src_dir, 'Makefile' ) || -f File::Spec->catfile( $src_dir, 'makefile' ) || -f File::Spec->catfile( $src_dir, 'GNUmakefile' ) ) {
            return 'make';
        }
        return undef;
    }

    method _acquire_sources ( $sources, $src_dir ) {
        return unless defined $sources && @$sources;
        my $last_err;
        for my $src (@$sources) {
            my $commit;
            my $ok = eval {
                if ( defined $src->{git_url} ) {
                    $commit = $fetcher->checkout_git(
                        $src->{git_url}, $src_dir,
                        ref        => $src->{ref}        // $src->{tag} // $src->{commit} // $src->{branch},
                        depth      => $src->{depth}      // 1,
                        submodules => $src->{submodules} // true
                    );
                }
                elsif ( defined $src->{url} ) {
                    $fetcher->fetch_and_extract(
                        $src->{url}, $src_dir,
                        sha256           => $src->{sha256},
                        filename         => $src->{filename},
                        strip_components => $src->{strip_components} // 1,
                        format           => $src->{format}
                    );
                    $commit = undef;
                }
                else {
                    die "Source entry missing both 'url' and 'git_url'\n";
                }
                $self->_apply_source_subdir( $src, $src_dir );
                1;
            };
            return ( $commit, $src ) if $ok;
            $last_err = $@;
        }
        die $last_err if defined $last_err;
        return;
    }

    my sub _looks_like_patch_archive ($name) {
        return false unless defined $name && $name ne '';
        my $lc = lc($name);
        return $lc =~ /\.(?:tar\.gz|tgz|tar\.bz2|tbz2?|tar\.xz|txz|tar\.zst|tzst|tar|zip|7z)\z/ ? true : false;
    }

    my sub _patch_files_in_dir ($dir) {
        my @files;
        File::Find::find(
            {   no_chdir => 1,
                wanted   => sub { push @files, $File::Find::name if -f $File::Find::name }
            },
            $dir
        );
        @files = sort @files;
        my @preferred = grep { $_ =~ /\.(?:patch|diff)(?:\.(?:gz|xz|bz2|zst))?\z/i } @files;
        return @preferred ? @preferred : @files;
    }

    method _apply_patch_item ( $patch_file, $target_dir, %opts ) {
        my $strip   = $opts{strip} // 1;
        my $reverse = $opts{reverse} ? true : false;
        my $name    = $opts{name} // basename($patch_file);
        my $is_dir  = -d $patch_file;

        # Archive bundle: extract to temp then apply contained patch files.
        my $archive = ( $opts{archive} || ( !$is_dir && _looks_like_patch_archive($name) ) ) ? true : false;
        if ($archive) {
            my $work_dir = $opts{work_dir} // dirname($target_dir);
            my $tmp = File::Spec->catdir( $work_dir, '.xeno-patch-' . substr( Digest::SHA::sha256_hex($name . "\0" . $patch_file), 0, 16 ) );
            File::Path::remove_tree($tmp) if -d $tmp;
            Xeno::Util::ensure_dir($tmp);
            $fetcher->extract( $patch_file, $tmp, strip_components => 0 );
            return $self->_apply_patch_item( $tmp, $target_dir, strip => $strip, reverse => $reverse, name => $name, work_dir => $work_dir, archive => false );
        }

        if ($is_dir) {
            my @files = _patch_files_in_dir($patch_file);
            die "Patch directory '$patch_file' contains no patch files\n" unless @files;
            for my $f (@files) {
                # Nested archives inside a patch dir are supported.
                $self->_apply_patch_item( $f, $target_dir, strip => $strip, reverse => $reverse, work_dir => $opts{work_dir} );
            }
            return;
        }

        Xeno::Patch->apply_file( $patch_file, $target_dir, strip => $strip, reverse => $reverse );
        return;
    }

    method build_node ( $node, %opts ) {
        my $on_event      = $opts{on_event};
        my $recipe        = $node->{recipe}      // die "build_node requires a recipe on node '$node->{name}'\n";
        my $abi           = $node->{abi}         // Xeno::ABI->host_abi;
        my $host_abi      = $opts{host_abi}      // Xeno::ABI->host_abi;
        my $dep_receipts  = $opts{dep_receipts}  // [];
        my $tool_receipts = $opts{tool_receipts} // [];
        my $dep_digests   = $node->{dep_digests} // [ map { $_->digest } grep { defined $_->digest } @$dep_receipts ];
        my $eval          = $node->{evaluation}  // {};
        my $eff_recipe_hash = $node->{recipe_hash} // $eval->{recipe_hash} // $recipe->recipe_hash;
        my $digest        = $node->{digest}      // $store->compute_digest(
            name         => $recipe->name,
            version      => $node->{version},
            kind         => $node->{kind} // $recipe->kind,
            recipe_hash  => $eff_recipe_hash,
            abi          => $abi,
            options      => $node->{options} // {},
            dependencies => $dep_digests
        );
        my $slot = $store->slot_dir(
            name    => $recipe->name,
            version => $node->{version},
            abi_key => $node->{abi_key} // $abi->abi_key( $node->{kind} // $recipe->kind ),
            digest  => $digest
        );
        return $store->load_receipt($slot) if !$opts{force} && $store->has_slot($slot);
        my $work = $store->prepare_work($digest);

        if ( ( $node->{sources} // [] )->@* ) {
            $on_event->( 'log', $node, 'fetching sources...' ) if $on_event;
        }
        my ( $commit, $acquired_src ) = $self->_acquire_sources( $node->{sources} // [], $work->{src} );
        my $patches = $node->{patches} // $eval->{patches} // [];
        if (@$patches) {
            $on_event->( 'log', $node, 'applying patches...' ) if $on_event;
            my $src_root = $work->{src};
            my $src_subdir = ( ref($acquired_src) eq 'HASH' && defined $acquired_src->{subdir} && $acquired_src->{subdir} ne '' )
                ? $acquired_src->{subdir}
                : undef;
            for my $p (@$patches) {
                my $strip   = $p->{strip} // 1;
                my $reverse = $p->{reverse} ? true : false;
                my $target  = $src_root;
                my $psub    = $p->{subdir} // $src_subdir;
                if ( defined $psub && $psub ne '' ) {
                    my $cand = File::Spec->catdir( $src_root, grep { $_ ne '' } split m{[/\\]+}, $psub );
                    $target = $cand if -d $cand;
                }
                if ( defined $p->{content} ) {
                    Xeno::Patch->apply_text( $p->{content}, $target, strip => $strip, reverse => $reverse );
                }
                elsif ( defined $p->{path} ) {
                    $self->_apply_patch_item( $p->{path}, $target, strip => $strip, reverse => $reverse, work_dir => $work->{bld}, archive => $p->{archive} );
                }
                elsif ( defined $p->{url} ) {
                    my $name  = $p->{filename} // basename( $p->{url} );
                    my $pfile = $fetcher->download( $p->{url}, File::Spec->catfile( $work->{bld}, $name ), sha256 => $p->{sha256} );
                    $self->_apply_patch_item( $pfile, $target, strip => $strip, reverse => $reverse, work_dir => $work->{bld}, archive => $p->{archive}, name => $name );
                }
                else {
                    die "Patch entry has no content/path/url\n";
                }
            }
        }
        my $env    = $self->build_environment( $abi, $dep_receipts, $tool_receipts );
        my $first_src       = $acquired_src // ( $node->{sources} // [] )->[0];
        my $eff_driver      = $eval->{driver}      // $recipe->driver;
        my $eff_driver_args = $eval->{driver_args} // $recipe->driver_args;
        if ( ref($first_src) eq 'HASH' ) {
            $eff_driver = $first_src->{driver} if defined $first_src->{driver} && $first_src->{driver} ne '';
            if ( ref( $first_src->{cmake_args} ) eq 'ARRAY' && $first_src->{cmake_args}->@* ) {
                $eff_driver_args = [
                    ( ref($eff_driver_args) eq 'ARRAY' ? $eff_driver_args->@* : () ),
                    $first_src->{cmake_args}->@*
                ];
            }
        }
        # Auto-detect driver when recipe/source didn't declare one (or declared
        # custom but has no build hook). Explicit non-custom drivers win.
        my $need_detect = ( !defined($eff_driver) || $eff_driver eq '' || $eff_driver eq 'custom' ) && !defined( $recipe->build_hook );
        if ($need_detect) {
            my $probe_dir = $work->{src};
            if ( ref($first_src) eq 'HASH' && defined $first_src->{subdir} && $first_src->{subdir} ne '' ) {
                my $cand = File::Spec->catdir( $work->{src}, grep { $_ ne '' } split m{[/\\]+}, $first_src->{subdir} );
                $probe_dir = $cand if -d $cand;
            }
            my $detected = $self->detect_driver( $probe_dir, undef );
            $eff_driver = $detected if defined $detected;
        }
        my $ctx    = Xeno::Build::Context->new(
            abi        => $abi,
            host_abi   => $host_abi,
            name       => $recipe->name,
            version    => $node->{version},
            kind       => $node->{kind} // $recipe->kind,
            src_dir    => $work->{src},
            build_dir  => $work->{bld},
            stage_dir  => $work->{stage},
            options    => $node->{options} // {},
            deps       => $dep_receipts,
            tools      => $tool_receipts,
            env        => $env,
            jobs       => $jobs,
            cmd_runner => $cmd_runner,
            builder    => $self,
            policies   => $node->{policies} // $eval->{policies} // {},
            driver     => $eff_driver,
            source     => $first_src
        );
        $recipe->prepare_hook->($ctx)   if defined $recipe->prepare_hook;
        $recipe->configure_hook->($ctx) if defined $recipe->configure_hook;
        $on_event->( 'log', $node, 'building artifacts...' ) if $on_event;
        if ( defined $recipe->build_hook ) {
            $recipe->build_hook->($ctx);
        }
        elsif ( defined $eff_driver && $eff_driver ne 'custom' ) {
            $self->run_driver( $eff_driver, $ctx, $eff_driver_args );
        }
        elsif ( ( $node->{kind} // $recipe->kind ) eq 'header_only' ) {
            $self->run_driver( 'header_only', $ctx );
        }
        elsif ( ( $node->{sources} // [] )->@* ) {
            # Last resort: if it looks like a source tree we recognize, build it;
            # otherwise stage it as an archive/binary payload.
            my $fallback = $self->detect_driver( $ctx->src_dir, $ctx ) // 'archive';
            $self->run_driver( $fallback, $ctx, $eff_driver_args );
        }
        $self->unnest_destdir( $work->{stage} );
        my $scanned = $self->scan_stage( $work->{stage}, $abi, $ctx->kind );
        $self->fixup_apple_rpaths( $ctx, $scanned->{shared_libs} );
        my $draft = Xeno::Receipt->new(
            name              => $recipe->name,
            version           => $node->{version},
            kind              => $ctx->kind,
            source            => 'sandbox',
            provider          => $node->{provider} // 'recipe',
            abi_key           => $abi->abi_key( $ctx->kind ),
            digest            => $digest,
            recipe_hash       => $eff_recipe_hash,
            commit            => $commit,
            prefix            => $work->{stage},
            bin_dirs          => [ Xeno::Util::dedup_first( $ctx->bin_dirs,     $scanned->{bin_dirs}->@* ) ],
            include_dirs      => [ Xeno::Util::dedup_first( $ctx->include_dirs, $scanned->{include_dirs}->@* ) ],
            lib_dirs          => [ Xeno::Util::dedup_first( $ctx->lib_dirs,     $scanned->{lib_dirs}->@* ) ],
            pkgconfig_dirs    => $scanned->{pkgconfig_dirs},
            cmake_prefix_dirs => $scanned->{cmake_prefix_dirs},
            cflags            => [ Xeno::Util::dedup_first( ( $eval->{cflags} // [] )->@*, $ctx->cflags ) ],
            defines           => [ Xeno::Util::dedup_first( ( $eval->{defines} // [] )->@*, $ctx->defines ) ],
            ldflags           => [ Xeno::Util::dedup_first( ( $eval->{ldflags} // [] )->@*, $ctx->ldflags ) ],
            frameworks        => [ Xeno::Util::dedup_first( ( $eval->{frameworks} // [] )->@*, $ctx->frameworks ) ],
            libs              => [
                Xeno::Util::dedup_last(
                    ( $eval->{libs} // [] )->@*, $ctx->libs, ( ( $eval->{libs}->@* || $ctx->libs ) ? () : $scanned->{libs}->@* )
                )
            ],
            shared_libs  => [ Xeno::Util::dedup_first( $ctx->shared_libs, $scanned->{shared_libs}->@* ) ],
            static_libs  => [ Xeno::Util::dedup_last( $ctx->static_libs, $scanned->{static_libs}->@* ) ],
            options      => $node->{options} // {},
            dependencies => $dep_digests,
            components   => $node->{components} // $eval->{components} // {}
        );
        if ( defined $recipe->test_hook && !$opts{skip_test} ) {
            $on_event->( 'log', $node, 'running test verification...' ) if $on_event;
            my $test_ctx = Xeno::Build::Context->new(
                abi        => $abi,
                host_abi   => $host_abi,
                name       => $recipe->name,
                version    => $node->{version},
                kind       => $ctx->kind,
                src_dir    => $work->{src},
                build_dir  => $work->{bld},
                stage_dir  => $work->{stage},
                prefix     => $work->{stage},
                options    => $node->{options} // {},
                deps       => $dep_receipts,
                tools      => $tool_receipts,
                env        => $draft->build_env($env),
                jobs       => $jobs,
                cmd_runner => $cmd_runner,
                builder    => $self,
                policies   => $node->{policies} // $eval->{policies} // {},
                receipt    => $draft,
                driver     => $eff_driver,
                source     => $first_src
            );
            $recipe->test_hook->($test_ctx);
        }
        return $store->promote( $work->{stage}, $draft );
    }

    method build_plan ( $plan, %opts ) {
        die "build_plan() expects a resolver plan hashref\n" unless ref($plan) eq 'HASH' && ref( $plan->{order} ) eq 'ARRAY';
        my $pin_roots = exists $opts{pin_roots} ? $opts{pin_roots} : true;
        my $host_abi  = $plan->{host_abi} // Xeno::ABI->host_abi;
        my $on_event  = $opts{on_event};
        my %receipts;
        for my $key ( $plan->{order}->@* ) {
            my $node   = $plan->{nodes}{$key};
            my $action = $node->{action};
            if ( $action eq 'reuse_store' ) {
                $on_event->( 'pass', $node, 'cached' ) if $on_event;
                $receipts{$key} = $node->{receipt};
            }
            elsif ( $action eq 'reuse_system' ) {
                $on_event->( 'pass', $node, 'system' ) if $on_event;
                $receipts{$key} = $node->{receipt};
            }
            elsif ( $action eq 'provider_install' ) {
                $on_event->( 'start', $node, "installing via $node->{provider}" ) if $on_event;
                die "No provider_installer configured for '$node->{provider}::$node->{name}'\n" unless defined $provider_installer;
                my @dep_receipts  = map { $receipts{ $_->{key} } } grep { $_->{role} eq 'target' } ( $node->{edges} // [] )->@*;
                my @tool_receipts = map { $receipts{ $_->{key} } } grep { $_->{role} eq 'tool' }   ( $node->{edges} // [] )->@*;
                my $r             = eval { $provider_installer->( $node, \@dep_receipts, \@tool_receipts ) };
                if ( my $err = $@ ) {
                    $on_event->( 'fail', $node, 'failed' ) if $on_event;
                    die $err;
                }
                $on_event->( 'pass', $node, 'done' ) if $on_event;
                $receipts{$key} = $r;
            }
            elsif ( $action eq 'build' ) {
                $on_event->( 'start', $node, 'building' ) if $on_event;
                my @dep_receipts  = map { $receipts{ $_->{key} } } grep { $_->{role} eq 'target' } ( $node->{edges} // [] )->@*;
                my @tool_receipts = map { $receipts{ $_->{key} } } grep { $_->{role} eq 'tool' }   ( $node->{edges} // [] )->@*;
                my $r             = eval {
                    $self->build_node(
                        $node,
                        host_abi      => $host_abi,
                        dep_receipts  => \@dep_receipts,
                        tool_receipts => \@tool_receipts,
                        on_event      => $on_event,
                        force         => $opts{force},
                        skip_test     => $opts{skip_test}
                    );
                };
                if ( my $err = $@ ) {
                    $on_event->( 'fail', $node, 'failed' ) if $on_event;
                    die $err;
                }
                $on_event->( 'pass', $node, 'done' ) if $on_event;
                $receipts{$key} = $r;
            }
            else {
                die "Unsupported plan action '$action' for '$node->{name}'\n";
            }
        }
        if ($pin_roots) {
            for my $rk ( ( $plan->{roots} // [] )->@* ) {
                my $r = $receipts{$rk} // next;
                next unless $r->source eq 'sandbox' && defined $r->digest;
                $store->pin_root( $r, spec => defined( $plan->{nodes}{$rk}{spec} ) ? "$plan->{nodes}{$rk}{spec}" : $r->name );
            }
        }
        return { plan => $plan, receipts => \%receipts, roots => [ map { $receipts{$_} } ( $plan->{roots} // [] )->@* ] };
    }
}
