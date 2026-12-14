use v5.40;
use experimental qw[class builtin];
class Xeno::Tool::Cmake v0.0.1 {
    use File::Spec ();
    use Xeno::Util qw[find_in_env_path];
    my sub norm_opt_list ($v) {
        return () unless defined $v;
        return $v->@* if ref($v) eq 'ARRAY';
        return grep { $_ ne '' } split /\s+/, trim($v);
    }
    my sub eval_driver_args ( $args_spec, $ctx ) {
        return () unless defined $args_spec;
        if ( ref($args_spec) eq 'CODE' ) {
            my @res = $args_spec->($ctx);
            return map { ref($_) eq 'ARRAY' ? @$_ : $_ } grep {defined} @res;
        }
        return $args_spec->@* if ref($args_spec) eq 'ARRAY';
        return ()             if ref($args_spec) eq 'HASH';
        return ($args_spec);
    }

    method cmake_bin ($ctx) {
        return $ctx->tool_bin('cmake') // 'cmake';
    }

    method _maybe_setup_zig_cc ( $ctx, $caps, $extra_args ) {
        return $ctx unless defined $caps;
        my $cc_info     = $caps->c_compiler;
        my $cxx_info    = $caps->cxx_compiler;
        my $use_zig_c   = ( ( $cc_info->{via}  // '' ) eq 'zig-cc' )  && !grep {/\A-DCMAKE_C_COMPILER=/} @$extra_args;
        my $use_zig_cxx = ( ( $cxx_info->{via} // '' ) eq 'zig-c++' ) && !grep {/\A-DCMAKE_CXX_COMPILER=/} @$extra_args;
        return $ctx unless $use_zig_c || $use_zig_cxx;
        my $shimdir = File::Spec->catdir( $ctx->build_dir, '.xeno-zig-cc' );
        my %env_ov;

        if ( $ctx->host_abi->is_windows ) {
            if ($use_zig_c) {
                my $zig = $cc_info->{tool};
                my $bat = File::Spec->catfile( $shimdir, 'zig-cc.bat' );
                Xeno::Util::write_bytes( $bat, "\@echo off\r\n\"$zig\" cc %*\r\n" );
                $env_ov{CC} = $bat;
            }
            if ($use_zig_cxx) {
                my $zig = $cxx_info->{tool};
                my $bat = File::Spec->catfile( $shimdir, 'zig-cxx.bat' );
                Xeno::Util::write_bytes( $bat, "\@echo off\r\n\"$zig\" c++ %*\r\n" );
                $env_ov{CXX} = $bat;
            }
        }
        else {
            if ($use_zig_c) {
                my $zig = $cc_info->{tool};
                my $sh  = File::Spec->catfile( $shimdir, 'zig-cc' );
                Xeno::Util::write_bytes( $sh, "#!/bin/sh\nexec \"$zig\" cc \"\$@\"\n" );
                chmod 0755, $sh;
                $env_ov{CC} = $sh;
            }
            if ($use_zig_cxx) {
                my $zig = $cxx_info->{tool};
                my $sh  = File::Spec->catfile( $shimdir, 'zig-cxx' );
                Xeno::Util::write_bytes( $sh, "#!/bin/sh\nexec \"$zig\" c++ \"\$@\"\n" );
                chmod 0755, $sh;
                $env_ov{CXX} = $sh;
            }
        }
        return %env_ov ? $ctx->_with_driver_opts( env => \%env_ov ) : $ctx;
    }

    method configure ( $ctx, $driver_args = undef, %opts ) {
        my $abi        = $ctx->abi;
        my $src_meta   = ref( $ctx->source ) eq 'HASH' ? $ctx->source : {};
        my $subdir     = $opts{subdir};
        my $src_root   = defined $subdir ? File::Spec->catdir( $ctx->src_dir, $subdir ) : $ctx->src_dir;
        my $build_type = $opts{build_type} // ( $ctx->is_debug ? 'Debug' : 'Release' );
        my @extra_args = ( eval_driver_args( $driver_args, $ctx ), norm_opt_list( $opts{configs} ) );
        my $caps;
        if ( !$ctx->cmd_runner ) {
            require Xeno::Capabilities;
            $caps = Xeno::Capabilities->new( host_abi => $ctx->host_abi, env => $ctx->env );
            if ( !$caps->has_cmake && !defined( $ctx->tool_bin('cmake') ) ) {
                my @hints = $caps->remediation_for('cmake');
                my $hint  = @hints ? "\nHint: $hints[0]" : '';
                die "Required build tool 'cmake' is not installed or not on PATH$hint\n";
            }
        }
        my $cmake = $self->cmake_bin($ctx);
        my @cfg   = ( $cmake, '-S', $src_root, '-B', $ctx->build_dir );
        push @cfg, "-DCMAKE_BUILD_TYPE=$build_type"            unless grep {/\A-DCMAKE_BUILD_TYPE=/} @extra_args;
        push @cfg, '-DCMAKE_INSTALL_PREFIX=' . $ctx->stage_dir unless grep {/\A-DCMAKE_INSTALL_PREFIX=/} @extra_args;
        push @cfg, '-DCMAKE_INSTALL_LIBDIR=lib'                unless grep {/\A-DCMAKE_INSTALL_LIBDIR=/} @extra_args;
        push @cfg, '-DBUILD_SHARED_LIBS=' . ( $ctx->is_shared ? 'ON' : 'OFF' ) unless grep {/\A-DBUILD_SHARED_LIBS=/} @extra_args;
        if ( my $prefix_path = $ctx->env->{CMAKE_PREFIX_PATH} ) {
            push @cfg, "-DCMAKE_PREFIX_PATH=$prefix_path" unless grep {/\A-DCMAKE_PREFIX_PATH=/} @extra_args;
        }
        my $gen = $opts{generator} // $src_meta->{cmake_generator} // $ctx->option('cmake_generator')
            // ( $ctx->policy('package.cmake_generator.ninja') ? 'Ninja' : undef );
        if ( !defined $gen && !$ctx->is_cross ) {
            if ( defined $ctx->tool_bin('ninja') ) {
                $gen = 'Ninja';
            }
            elsif ( $abi->is_windows && $abi->is_mingw ) {
                $gen = 'MinGW Makefiles';
            }
        }
        if ( defined $gen ) {
            push @cfg, '-G', $gen;
            if ( $gen eq 'MinGW Makefiles' ) {
                push @cfg, '-DCMAKE_SH=CMAKE_SH-NOTFOUND';
                if ( !find_in_env_path( 'mingw32-make', $ctx->env, $ctx->host_abi ) ) {
                    my $gm = $ctx->tool_bin('gmake') // $ctx->tool_bin('make');
                    if ( defined $gm ) {
                        push @cfg, "-DCMAKE_MAKE_PROGRAM=$gm";
                    }
                    elsif ( defined $caps ) {
                        my @hints = $caps->remediation_for('make');
                        my $hint  = @hints ? "\nHint: $hints[0]" : '';
                        die "CMake 'MinGW Makefiles' requires 'mingw32-make', 'gmake', or 'make'$hint\n";
                    }
                }
            }
        }
        elsif ( $abi->is_windows && !$abi->is_mingw ) {
            push @cfg, '-A', $abi->cmake_arch;
        }
        elsif ( defined $caps && !$caps->has_make ) {
            my @hints = $caps->remediation_for(qw[make ninja]);
            my $hint  = @hints ? "\nHint: $hints[0]" : '';
            die "CMake requires either 'ninja' or 'make' to generate a build system$hint\n";
        }
        if ( $ctx->is_cross ) {
            push @cfg, '-DCMAKE_SYSTEM_NAME=' . $abi->cmake_system_name unless grep {/\A-DCMAKE_SYSTEM_NAME=/} @extra_args;
            push @cfg, '-DCMAKE_SYSTEM_PROCESSOR=' . $abi->cmake_arch
                unless ( $abi->is_windows && !$abi->is_mingw ) || grep {/\A-DCMAKE_SYSTEM_PROCESSOR=/} @extra_args;
            push @cfg, '-DCMAKE_SYSROOT=' . $abi->sysroot                         if defined $abi->sysroot;
            push @cfg, '-DCMAKE_TOOLCHAIN_FILE=' . $ctx->option('toolchain_file') if defined $ctx->option('toolchain_file');
        }
        $ctx = $self->_maybe_setup_zig_cc( $ctx, $caps, \@extra_args );
        my @cflags   = ( $ctx->cflags,   norm_opt_list( $opts{cflags} ),   norm_opt_list( $opts{cxflags} ) );
        my @cxxflags = ( $ctx->cxxflags, norm_opt_list( $opts{cxxflags} ), norm_opt_list( $opts{cxflags} ) );
        my @ldflags  = ( $ctx->ldflags,  norm_opt_list( $opts{ldflags} ) );
        push @cfg, '-DCMAKE_C_FLAGS=' . join( ' ', @cflags )              if @cflags;
        push @cfg, '-DCMAKE_CXX_FLAGS=' . join( ' ', @cxxflags )          if @cxxflags;
        push @cfg, '-DCMAKE_SHARED_LINKER_FLAGS=' . join( ' ', @ldflags ) if @ldflags;
        push @cfg, '-DCMAKE_EXE_LINKER_FLAGS=' . join( ' ', @ldflags )    if @ldflags;
        push @cfg, @extra_args;
        return $ctx->run(@cfg);
    }

    method build ( $ctx, %opts ) {
        my $build_type = $opts{build_type} // ( $ctx->is_debug ? 'Debug' : 'Release' );
        my $cmake      = $self->cmake_bin($ctx);
        return $ctx->run( $cmake, '--build', $ctx->build_dir, '--config', $build_type, '--parallel', $ctx->jobs );
    }

    method install ( $ctx, %opts ) {
        my $build_type = $opts{build_type} // ( $ctx->is_debug ? 'Debug' : 'Release' );
        my $cmake      = $self->cmake_bin($ctx);
        return $ctx->run( $cmake, '--install', $ctx->build_dir, '--config', $build_type );
    }

    method run_all ( $ctx, $driver_args = undef, %opts ) {
        $self->configure( $ctx, $driver_args, %opts );
        $self->build( $ctx, %opts );
        $self->install( $ctx, %opts );
        return true;
    }
};
#
1;
