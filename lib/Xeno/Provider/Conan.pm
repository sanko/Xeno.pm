use v5.40;
use experimental qw[class builtin];
#
class Xeno::Provider::Conan v0.0.1 : isa(Xeno::Provider) {
    use File::Spec ();
    use Xeno::ABI      ();
    use Xeno::Provider ();
    use Xeno::Receipt  ();
    use Xeno::Spec     ();
    use Xeno::Util     ();
    use Xeno::Version  ();
    method id ()             {'conan'}
    method supports_cross () {true}
    method available ()      { defined $self->find_bin('conan') }
    my sub conan_settings_for ($abi) {
        return () unless defined $abi;
        my @s;
        if ( $abi->os ) {
            my %os_map = ( linux => 'Linux', windows => 'Windows', macosx => 'Macos', freebsd => 'FreeBSD' );
            push @s, '-s:h', 'os=' . ( $os_map{ $abi->os } // ucfirst( $abi->os ) );
        }
        if ( $abi->arch ) {
            my %arch_map = ( x64 => 'x86_64', a64 => 'armv8', x86 => 'x86', a32 => 'armv7' );
            push @s, '-s:h', 'arch=' . ( $arch_map{ $abi->arch } // $abi->arch );
        }
        return @s;
    }

    method info ( $spec, %opts ) {
        $spec = Xeno::Spec->parse($spec) unless $spec isa Xeno::Spec;
        my $bin = $self->find_bin('conan') // return undef;
        my $pkg = $spec->name;
        my ( $out, $rc ) = $self->capture( $bin, 'list', '--format=json', "$pkg/*" );
        my @found_vers;
        if ( $rc == 0 && $out =~ /\A\s*\{/ ) {
            my $data;
            try { $data = Xeno::Util::decode_json( $out, utf8 => ( utf8::is_utf8($out) ? false : true ) ) } catch ($e) {
                $data = undef
            };
            if ( ref($data) eq 'HASH' ) {
                for my $remote ( values %$data ) {
                    next unless ref($remote) eq 'HASH';
                    for my $ref_str ( keys %$remote ) {
                        if ( $ref_str =~ m{\A\Q$pkg\E/([^#@]+)}i ) {
                            push @found_vers, $1;
                        }
                    }
                }
            }
        }
        if ( !@found_vers ) {
            ( $out, $rc ) = $self->capture( $bin, 'search', '--raw', $pkg );
            if ( $rc == 0 ) {
                while ( $out =~ m{\b\Q$pkg\E/([0-9A-Za-z._+-]+)}g ) {
                    push @found_vers, $1;
                }
            }
        }
        return undef unless @found_vers;
        my %uniq = map { $_ => true } @found_vers;
        my $best = $self->select_best_version( $spec, keys %uniq ) // return undef;
        my $abi  = $self->normalize_abi( $opts{abi} );
        return Xeno::Receipt->new(
            name     => $pkg,
            version  => $best,
            kind     => 'library',
            source   => 'sandbox',
            provider => $self->id,
            abi_key  => $abi->abi_key('library')
        );
    }

    method install ( $spec, %opts ) {
        $spec = Xeno::Spec->parse($spec) unless $spec isa Xeno::Spec;
        my $bin  = $self->find_bin('conan') // die "Provider 'conan' is not available\n";
        my $abi  = $self->normalize_abi( $opts{abi} );
        my $info = $self->info( $spec, %opts, abi => $abi );
        my $ver  = defined($info) ? $info->version : $spec->version_string;
        die "Cannot resolve version for conan package '" . $spec->to_string . "'\n" unless defined $ver;
        return $self->install_staged(
            name    => $spec->name,
            version => $ver,
            ( defined($info) && defined( $info->description ) ? ( description => $info->description ) : () ),
            ( defined($info) && defined( $info->homepage )    ? ( homepage    => $info->homepage )    : () ),
            ( defined($info) && defined( $info->license )     ? ( license     => $info->license )     : () ),
            kind        => 'library',
            abi         => $abi,
            options     => $spec->options,
            recipe_hash => "conan:$ver",
            builder     => sub ($work) {
                my $stage_dir = $work->{stage};
                my @cmd       = ( $bin, 'install', '--requires=' . $spec->name . "/$ver", '-g', 'PkgConfigDeps', '-of=' . $stage_dir );
                push @cmd, conan_settings_for($abi);
                $self->run_cmd(@cmd) or die "conan install failed for '" . $spec->to_string . "'\n";
                my %fields = ( pkgconfig_dirs => [$stage_dir] );
                require Xeno::Probe;
                my $probe = Xeno::Probe->new( target_abi => $abi, pkgconfig_dirs => [$stage_dir] );
                my $pc    = eval { $probe->probe_pkgconfig( $spec->name ) };

                if ( !defined $pc && opendir( my $dh, $stage_dir ) ) {
                    my @pcs = sort grep { /\.pc\z/i && -f File::Spec->catfile( $stage_dir, $_ ) } readdir($dh);
                    closedir($dh);
                    if (@pcs) {
                        my @parsed = grep {defined} map {
                            ( my $m = $_ ) =~ s/\.pc\z//i;
                            eval { $probe->probe_pkgconfig($m) };
                        } @pcs;
                        $pc = @parsed > 1 ? $parsed[0]->combine( @parsed[ 1 .. $#parsed ] ) : $parsed[0] if @parsed;
                    }
                }
                if ( defined $pc ) {
                    $fields{include_dirs} = [ $pc->include_dirs ];
                    $fields{lib_dirs}     = [ $pc->lib_dirs ];
                    $fields{defines}      = [ $pc->defines ];
                    $fields{cflags}       = [ $pc->cflags ];
                    $fields{ldflags}      = [ $pc->ldflags ];
                    $fields{frameworks}   = [ $pc->frameworks ];
                    $fields{libs}         = [ $pc->libs ];
                    $fields{shared_libs}  = [ $pc->shared_libs ];
                    $fields{static_libs}  = [ $pc->static_libs ];
                }
                return \%fields;
            }
        );
    }
};
#
1;

=pod

=encoding utf-8

=head1 NAME

Xeno::Provider::Conan - Conan C/C++ package provider

=head1 SYNOPSIS

    xeno info conan::fmt
    xeno install conan::fmt@^11.0

=head1 DESCRIPTION

Sandboxed provider for Conan 1 and 2 (C<conan::>). Queries C<conan list --format=json> (with C<conan search --raw>
fallback), passes cross-target C<-s:h os=...> / C<-s:h arch=...> settings, and stages C<conan install -g PkgConfigDeps>
into L<Xeno::Store>.

=head1 SEE ALSO

L<Xeno::Provider>, L<Xeno::ABI>

=cut
