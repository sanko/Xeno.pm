use v5.40;
use experimental qw[class builtin];
class Xeno::Tool::Make v0.0.1 {
    use File::Spec ();

    method make_bin ($ctx) {
        return $ctx->tool_bin('nmake') // $ctx->tool_bin('make') // 'nmake' if $ctx->is_windows && $ctx->is_msvc;
        my @order = $ctx->is_windows ? qw[make gmake mingw32-make] : $ctx->host_abi->is_bsd ? qw[gmake make] : qw[make gmake];
        for my $cand (@order) {
            my $found = $ctx->tool_bin($cand);
            return $found if defined $found;
        }
        require Xeno::Capabilities;
        my $caps = Xeno::Capabilities->new( host_abi => $ctx->host_abi, env => $ctx->env );
        return $caps->make_bin if defined $caps->make_bin;
        return $ctx->is_windows ? ( $ctx->is_msvc ? 'nmake' : 'mingw32-make' ) : 'make';
    }

    method make ( $ctx, $argv = [], %opts ) {
        my $make    = $self->make_bin($ctx);
        my $src_dir = $opts{dir} // ( defined $opts{subdir} ? File::Spec->catdir( $ctx->src_dir, $opts{subdir} ) : $ctx->src_dir );
        my @cmd     = ($make);
        push @cmd, ( $make =~ /nmake/i ? ( '/F', $opts{makefile} ) : ( '-f', $opts{makefile} ) ) if defined $opts{makefile} && $opts{makefile} ne '';
        push @cmd, 'VERBOSE=1', 'V=1' if $opts{verbose};
        push @cmd, @$argv;
        return $ctx->run_in( $src_dir, @cmd );
    }

    method build ( $ctx, $configs = [], %opts ) {
        my $make = $self->make_bin($ctx);
        my @argv;
        push @argv, '-j' . ( $opts{jobs} // $ctx->jobs ) unless $make =~ /nmake/i;
        if ( ref($configs) eq 'HASH' ) {
            for my $k ( sort keys %$configs ) {
                my $v = $configs->{$k};
                push @argv, defined($v) && $v ne '' ? "$k=$v" : $k;
            }
        }
        elsif ( ref($configs) eq 'ARRAY' ) {
            push @argv, @$configs;
        }
        return $self->make( $ctx, \@argv, %opts );
    }

    method install ( $ctx, $configs = [], %opts ) {
        my @argv = ('install');
        push @argv, 'PREFIX=' . $ctx->stage_dir unless $opts{no_prefix};
        if ( ref($configs) eq 'HASH' ) {
            for my $k ( sort keys %$configs ) {
                my $v = $configs->{$k};
                push @argv, defined($v) && $v ne '' ? "$k=$v" : $k;
            }
        }
        elsif ( ref($configs) eq 'ARRAY' ) {
            push @argv, @$configs;
        }
        return $self->make( $ctx, \@argv, %opts );
    }

    method run_all ( $ctx, $driver_args = undef, %opts ) {
        $ctx = ctx_with_env_flags( $ctx, %opts );
        $ctx = $ctx->_with_msvc_env() unless $ctx->cmd_runner;
        $ctx = $ctx->_with_zig_cc()   unless $ctx->cmd_runner;
        my $src_meta = ref( $ctx->source ) eq 'HASH' ? $ctx->source : {};
        my @extra    = ( eval_driver_args( $driver_args, $ctx ), norm_opt_list( $opts{configs} ) );
        $self->build( $ctx, \@extra, %opts );
        $self->install( $ctx, \@extra, %opts ) unless $src_meta->{no_install} || $opts{no_install};
        return true;
    }
};
#
1;
