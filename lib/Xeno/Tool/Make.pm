use v5.40;
use experimental qw[class builtin];
class Xeno::Tool::Make v0.0.1 {
    use File::Spec ();

    method make_bin ($ctx) {
        if ( $ctx->is_windows && $ctx->is_msvc ) {
            return $ctx->tool_bin('nmake') // 'nmake';
        }
        return $ctx->tool_bin('make') // $ctx->tool_bin('gmake')
            // ( $ctx->is_windows ? ( $ctx->tool_bin('mingw32-make') // 'mingw32-make' ) : 'make' );
    }

    method make ( $ctx, $argv = [], %opts ) {
        my $make    = $self->make_bin($ctx);
        my $src_dir = $opts{dir} // ( defined $opts{subdir} ? File::Spec->catdir( $ctx->src_dir, $opts{subdir} ) : $ctx->src_dir );
        my @cmd     = ($make);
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
        my @argv = ( 'install', 'PREFIX=' . $ctx->stage_dir );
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
} 1;
