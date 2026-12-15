use v5.40;
use experimental qw[class builtin];
#
class Xeno::Provider::Conda v0.0.1 : isa(Xeno::Provider) {
    use File::Spec ();
    use Xeno::ABI      ();
    use Xeno::Provider ();
    use Xeno::Receipt  ();
    use Xeno::Spec     ();
    use Xeno::Util     ();
    use Xeno::Version  ();
    method id ()             {'conda'}
    method supports_cross () {true}
    my sub conda_platform_for ($abi) {
        return undef unless defined $abi;
        my $os   = $abi->os;
        my $arch = $abi->arch;
        if ( $os eq 'linux' ) {
            return $arch eq 'a64' ? 'linux-aarch64' : 'linux-64';
        }
        elsif ( $os eq 'windows' ) {
            return $arch eq 'a64' ? 'win-arm64' : 'win-64';
        }
        elsif ( $os =~ /\A(?:macosx|darwin)\z/ ) {
            return $arch eq 'a64' ? 'osx-arm64' : 'osx-64';
        }
        return "$os-$arch";
    }

    method conda_bin () {
        return $self->bin_path if defined $self->bin_path;
        return $self->find_bin('micromamba') // $self->find_bin('mamba') // $self->find_bin('conda');
    }
    method available () { defined $self->conda_bin }

    method info ( $spec, %opts ) {
        $spec = Xeno::Spec->parse($spec) unless $spec isa Xeno::Spec;
        my $bin = $self->conda_bin // return undef;
        my ( $out, $rc ) = $self->capture( $bin, 'search', '--json', '-c', 'conda-forge', $spec->name );
        if ( $rc != 0 || $out !~ /\S/ ) {
            ( $out, $rc ) = $self->capture( $bin, 'repoquery', 'search', '--json', '-c', 'conda-forge', $spec->name );
        }
        return undef if $rc != 0 || $out !~ /\S/;
        my $data;
        try { $data = Xeno::Util::decode_json( $out, utf8 => false ) } catch ($e) {
            return undef
        };
        return undef unless defined $data;
        my @records;
        if ( ref($data) eq 'HASH' ) {
            if ( ref( $data->{result} ) eq 'HASH' && ref( $data->{result}{pkgs} ) eq 'ARRAY' ) {
                @records = $data->{result}{pkgs}->@*;
            }
            elsif ( ref( $data->{ $spec->name } ) eq 'ARRAY' ) {
                @records = $data->{ $spec->name }->@*;
            }
            else {
                for my $k ( keys %$data ) {
                    push @records, $data->{$k}->@* if ref( $data->{$k} ) eq 'ARRAY';
                }
            }
        }
        elsif ( ref($data) eq 'ARRAY' ) {
            @records = @$data;
        }
        my %versions;
        my %rec_by_ver;
        for my $r (@records) {
            my $v = $r->{version};
            next unless defined $v && $v =~ /\S/;
            $versions{$v} = true;
            $rec_by_ver{$v} //= $r;
        }
        my @compat;
        for my $v ( keys %versions ) {
            if ( !$spec->has_version || $spec->matches_version($v) ) {
                push @compat, $v;
            }
        }
        return undef unless @compat;
        my $best     = $self->select_best_version( $spec, keys %versions ) // return undef;
        my $best_rec = $rec_by_ver{$best}                                  // {};
        my $abi      = $self->normalize_abi( $opts{abi} );
        return Xeno::Receipt->new(
            name        => $spec->name,
            version     => $best,
            kind        => 'library',
            source      => 'sandbox',
            provider    => $self->id,
            abi_key     => $abi->abi_key('library'),
            description => $best_rec->{summary},
            homepage    => $best_rec->{home},
            license     => $best_rec->{license}
        );
    }

    method install ( $spec, %opts ) {
        $spec = Xeno::Spec->parse($spec) unless $spec isa Xeno::Spec;
        my $bin  = $self->conda_bin // die "Provider 'conda' is not available\n";
        my $abi  = $self->normalize_abi( $opts{abi} );
        my $info = $self->info( $spec, %opts, abi => $abi );
        my $ver  = defined($info) ? $info->version : $spec->version_string;
        return $self->install_staged(
            name    => $spec->name,
            version => ( $ver // 'latest' ),
            kind    => 'library',
            abi     => $abi,
            ( defined($info) && defined( $info->description ) ? ( description => $info->description ) : () ),
            ( defined($info) && defined( $info->homepage )    ? ( homepage    => $info->homepage )    : () ),
            ( defined($info) && defined( $info->license )     ? ( license     => $info->license )     : () ),
            options     => $spec->options,
            recipe_hash => "conda:" . ( $ver // 'latest' ),
            builder     => sub ($work) {
                my $stage_dir = $work->{stage};
                my @cmd       = ( $bin, 'create', '-y', '-c', 'conda-forge', '-p', $stage_dir );
                my $plat      = conda_platform_for($abi);
                push @cmd, '--platform', $plat if defined $plat;
                my $pkg_req = $spec->name . ( defined $ver ? "=$ver" : '' );
                push @cmd, $pkg_req;
                $self->run_cmd(@cmd) or die "conda create failed for '" . $spec->to_string . "'\n";
                my ( @bin_dirs, @inc_dirs, @lib_dirs, @pc_dirs );

                if ( $abi->is_windows ) {
                    for my $dir ( File::Spec->catdir( $stage_dir, 'Library', 'bin' ), File::Spec->catdir( $stage_dir, 'bin' ) ) {
                        push @bin_dirs, $dir if -d $dir;
                    }
                    for my $dir ( File::Spec->catdir( $stage_dir, 'Library', 'include' ), File::Spec->catdir( $stage_dir, 'include' ) ) {
                        push @inc_dirs, $dir if -d $dir;
                    }
                    for my $dir ( File::Spec->catdir( $stage_dir, 'Library', 'lib' ), File::Spec->catdir( $stage_dir, 'lib' ) ) {
                        push @lib_dirs, $dir if -d $dir;
                        my $pc = File::Spec->catdir( $dir, 'pkgconfig' );
                        push @pc_dirs, $pc if -d $pc;
                    }
                }
                else {
                    push @bin_dirs, File::Spec->catdir( $stage_dir, 'bin' )     if -d File::Spec->catdir( $stage_dir, 'bin' );
                    push @inc_dirs, File::Spec->catdir( $stage_dir, 'include' ) if -d File::Spec->catdir( $stage_dir, 'include' );
                    for my $sub (qw[lib lib64]) {
                        my $d = File::Spec->catdir( $stage_dir, $sub );
                        if ( -d $d ) {
                            push @lib_dirs, $d;
                            my $pc = File::Spec->catdir( $d, 'pkgconfig' );
                            push @pc_dirs, $pc if -d $pc;
                        }
                    }
                }
                return { bin_dirs => \@bin_dirs, include_dirs => \@inc_dirs, lib_dirs => \@lib_dirs, pkgconfig_dirs => \@pc_dirs };
            }
        );
    }
};
#
1;

=pod

=encoding utf-8

=head1 NAME

Xeno::Provider::Conda - Conda / Mamba / Micromamba conda-forge provider

=head1 SYNOPSIS

    xeno install conda::libpng@^1.6
    xeno install micromamba::zlib

=head1 DESCRIPTION

Sandboxed provider for C<conda::>, C<mamba::>, and C<micromamba::>. Auto-detects C<micromamba>, C<mamba>, or C<conda>,
queries C<conda-forge> JSON metadata, passes C<--platform> for cross targets, and creates isolated prefix environments
inside L<Xeno::Store> (scanning both Windows C<Library/> and POSIX C<include/>/C<lib/> layouts).

=head1 SEE ALSO

L<Xeno::Provider>, L<Xeno::ABI>

=cut
