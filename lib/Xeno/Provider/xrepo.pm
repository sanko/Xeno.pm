use v5.40;
use experimental qw[class builtin];
class Xeno::Provider::xrepo v0.0.1 {
    use File::Basename qw[basename dirname];
    use File::Spec    ();
    use Xeno::ABI     ();
    use Xeno::Receipt ();
    use Xeno::Spec    ();
    use Xeno::Util    ();
    field $xrepo_bin      : param : reader = undef;
    field $cmd_runner     : param = undef;
    field $capture_run    : param = undef;
    field $bootstrap_cb   : param = undef;
    field $auto_bootstrap : param = false;
    ADJUST {
        $xrepo_bin //= Xeno::Util::find_in_env_path( 'xrepo', \%ENV, $^O );
    }

    method ensure_xrepo (%opts) {
        return $xrepo_bin if defined $xrepo_bin && -e $xrepo_bin;
        $xrepo_bin = Xeno::Util::find_in_env_path( 'xrepo', \%ENV, $^O );
        return $xrepo_bin if defined $xrepo_bin;
        if ( ( $opts{bootstrap} // $auto_bootstrap ) && defined $bootstrap_cb ) {
            my $boot_receipt = $bootstrap_cb->();
            if ( $boot_receipt isa Xeno::Receipt ) {
                for my $bdir ( $boot_receipt->bin_dirs ) {
                    my $cand = Xeno::Util::find_in_env_path( 'xrepo', { PATH => $bdir }, $^O );
                    if ( defined $cand ) {
                        $xrepo_bin = $cand;
                        return $xrepo_bin;
                    }
                }
            }
        }
        die "xrepo executable not found on PATH (install xmake or run 'xeno install xmake')\n";
    }

    method format_pkg_arg ($spec) {
        my $s = $spec isa Xeno::Spec ? $spec : Xeno::Spec->parse($spec);
        return $s->name unless $s->has_version;
        return $s->name . ' ' . $s->version_string;
    }

    method build_cli_args ( $spec, $abi ) {
        my $s    = $spec isa Xeno::Spec ? $spec : Xeno::Spec->parse($spec);
        my $a    = $abi isa Xeno::ABI   ? $abi  : Xeno::ABI->parse($abi);
        my $pkg  = $self->format_pkg_arg($s);
        my $opts = $s->options;
        my $mode = lc( delete $opts->{mode} // 'release' );
        $mode = 'release' unless $mode eq 'debug' || $mode eq 'release';
        my $shared_opt = delete $opts->{shared};
        delete $opts->{system};
        my $kind_flag = ( $a->is_static || ( defined $shared_opt && !$shared_opt ) ) ? 'static' : 'shared';
        my @args      = ( '-p', $a->xrepo_plat, '-a', $a->xrepo_arch, '-m', $mode, '-k', $kind_flag );

        if (%$opts) {
            my @pairs;
            for my $k ( sort keys %$opts ) {
                my $v = $opts->{$k};
                if ( builtin::is_bool($v) ) {
                    push @pairs, "$k=" . ( $v ? 'y' : 'n' );
                }
                else {
                    push @pairs, "$k=$v";
                }
            }
            push @args, '--configs=' . join( ',', @pairs );
        }
        push @args, $pkg;
        return @args;
    }

    method _run_xrepo (@args) {
        my $bin = $self->ensure_xrepo;
        my @cmd = ( $bin, @args );
        if ( ref($cmd_runner) eq 'CODE' ) {
            return $cmd_runner->( \@cmd );
        }
        my $rc = system(@cmd);
        die "xrepo command failed (exit " . ( $rc >> 8 ) . "): @cmd\n" unless $rc == 0;
        return true;
    }

    method _capture_xrepo (@args) {
        my $bin = $self->ensure_xrepo;
        my @cmd = ( $bin, @args );
        if ( ref($capture_run) eq 'CODE' ) {
            return $capture_run->( \@cmd );
        }
        open my $old_err, '>&', \*STDERR;
        open STDERR,      '>',  File::Spec->devnull;
        my $ok = open my $fh, '-|', @cmd;
        open STDERR, '>&', $old_err if $old_err;
        close $old_err if $old_err;
        die "Failed to spawn '@cmd'\n" unless $ok;
        local $/;
        my $out = <$fh> // '';
        close $fh;
        die "xrepo command failed (exit " . ( $? >> 8 ) . "): @cmd\n" unless $? == 0;
        return $out;
    }

    method _cmd_prefix () {
        my $bin = $self->ensure_xrepo;
        if ( Xeno::Util::is_windows_os($^O) ) {

            # If xmake.exe lives alongside xrepo.bat, run it directly via CreateProcess
            my $dir   = dirname($bin);
            my $xmake = File::Spec->catfile( $dir, 'xmake.exe' );
            if ( -f $xmake ) {
                return ( $xmake, 'lua', 'private.xrepo' );
            }
            if ( $bin =~ /\.(?:bat|cmd)\z/i ) {
                my $comspec = $ENV{COMSPEC} // 'C:\\Windows\\System32\\cmd.exe';
                return ( $comspec, '/c', $bin );
            }
        }
        return ($bin);
    }

    method parse_fetch_json ( $json_str, $spec, $abi ) {
        my $s     = $spec isa Xeno::Spec ? $spec : Xeno::Spec->parse($spec);
        my $a     = $abi isa Xeno::ABI   ? $abi  : Xeno::ABI->parse($abi);
        my $data  = Xeno::Util::decode_json( $json_str, utf8 => false );
        my $entry = ref($data) eq 'ARRAY' ? $data->[0] : ref($data) eq 'HASH' ? $data : die "Unexpected JSON structure from xrepo fetch\n";
        die "xrepo fetch returned no package entries for '" . $s->name . "'\n" unless ref($entry) eq 'HASH';
        my @inc   = Xeno::Util::dedup_first( ( $entry->{includedirs} // [] )->@*, ( $entry->{sysincludedirs} // [] )->@* );
        my @ldirs = Xeno::Util::dedup_first( ( $entry->{linkdirs}    // [] )->@* );
        my @libs  = Xeno::Util::dedup_last( ( $entry->{links}        // [] )->@*, ( $entry->{syslinks} // [] )->@* );
        my @cf    = Xeno::Util::dedup_first( ( $entry->{cflags} // [] )->@*, ( $entry->{cxxflags} // [] )->@* );
        my @ldf   = Xeno::Util::dedup_first( ( $entry->{ldflags} // [] )->@*, ( $entry->{shflags} // [] )->@* );
        my @defs  = Xeno::Util::dedup_first( ( $entry->{defines}    // [] )->@* );
        my @fws   = Xeno::Util::dedup_first( ( $entry->{frameworks} // [] )->@* );
        my ( @shared, @static );

        for my $lf ( ( $entry->{libfiles} // [] )->@* ) {
            if ( $lf =~ /\.(?:so(?:\.\d+)*|dylib|dll|dll\.a)\z/i ) {
                push @shared, $lf;
            }
            elsif ( $lf =~ /\.(?:a|lib)\z/i ) {
                push @static, $lf;
            }
        }
        my $kind = ( !@libs && !@shared && !@static && @inc ) ? 'header_only' : 'library';
        return Xeno::Receipt->new(
            name         => $s->name,
            version      => $entry->{version},
            kind         => $kind,
            source       => 'sandbox',
            provider     => 'xrepo',
            abi_key      => $a->abi_key($kind),
            prefix       => $entry->{installdir},
            include_dirs => \@inc,
            lib_dirs     => \@ldirs,
            cflags       => \@cf,
            defines      => \@defs,
            ldflags      => \@ldf,
            frameworks   => \@fws,
            libs         => \@libs,
            shared_libs  => [ Xeno::Util::dedup_first(@shared) ],
            static_libs  => [ Xeno::Util::dedup_last(@static) ],
            options      => $s->options
        );
    }

    method install_and_fetch ( $spec, $abi ) {
        my @cli_args = $self->build_cli_args( $spec, $abi );
        $self->_run_xrepo( 'install', '-y', @cli_args );
        my $json = $self->_capture_xrepo( 'fetch', '--json', @cli_args );
        return $self->parse_fetch_json( $json, $spec, $abi );
    }
    }
