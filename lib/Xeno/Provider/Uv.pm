use v5.40;
use experimental qw[class builtin];
class Xeno::Provider::Uv v0.0.1 : isa(Xeno::Provider) {
    use File::Spec ();
    use Xeno::ABI      ();
    use Xeno::Provider ();
    use Xeno::Receipt  ();
    use Xeno::Spec     ();
    use Xeno::Util     ();
    use Xeno::Version  ();
    method id ()             {'uv'}
    method supports_cross () {false}

    method uv_bin () {
        return $self->bin_path if defined $self->bin_path;
        return $self->find_bin('uv');
    }

    method python_bin () {
        return $self->find_bin('python3') // $self->find_bin('python');
    }

    method available () {
        return defined( $self->uv_bin ) || defined( $self->python_bin );
    }

    method info ( $spec, %opts ) {
        $spec = Xeno::Spec->parse($spec) unless $spec isa Xeno::Spec;
        return undef                     unless $self->available;
        my $pkg  = $spec->name;
        my $url  = "https://pypi.org/pypi/$pkg/json";
        my $data = $self->get_json( $url, soft_offline => true );
        return undef unless ref($data) eq 'HASH';
        my @vers = keys( ( $data->{releases} // {} )->%* );
        push @vers, $data->{info}{version} if !@vers && defined $data->{info}{version};
        my @compat;

        for my $v (@vers) {
            my $matches = false;
            try { $matches = !$spec->has_version || $spec->matches_version($v) } catch ($e) {
            };
            push @compat, $v if $matches;
        }
        return undef unless @compat;
        my ($best) = sort { Xeno::Version::compare( $b, $a ) } @compat;
        my $abi    = $opts{abi}        // Xeno::ABI->host_abi;
        my $info_h = $data->{info}     // {};
        my $author = $info_h->{author} // $info_h->{author_email};
        return Xeno::Receipt->new(
            name        => $pkg,
            version     => $best,
            kind        => 'binary',
            source      => 'sandbox',
            provider    => $self->id,
            abi_key     => $abi->abi_key('binary'),
            description => $info_h->{summary},
            homepage    => $info_h->{home_page} // $info_h->{project_url},
            license     => $info_h->{license},
            authors     => [ defined($author) && $author ne '' ? ($author) : () ]
        );
    }

    method install ( $spec, %opts ) {
        $spec = Xeno::Spec->parse($spec)                        unless $spec isa Xeno::Spec;
        die "Provider 'uv' requires 'uv' or 'python' on PATH\n" unless $self->available;
        my $abi  = $opts{abi}                               // Xeno::ABI->host_abi;
        my $info = $self->info( $spec, %opts, abi => $abi ) // die "PyPI package '" . $spec->to_string . "' not found\n";
        my $ver  = $info->version;
        return $self->install_staged(
            name        => $spec->name,
            version     => $ver,
            kind        => 'binary',
            abi         => $abi,
            options     => $spec->options,
            recipe_hash => "pypi:$ver",
            description => $info->description,
            homepage    => $info->homepage,
            license     => $info->license,
            authors     => [ $info->authors ],
            builder     => sub ($work) {
                my $stage_dir = $work->{stage};
                my $is_win    = $abi->is_windows;
                my $bin_sub   = $is_win ? 'Scripts' : 'bin';
                my $vpy       = File::Spec->catfile( $stage_dir, $bin_sub, ( $is_win ? 'python.exe' : 'python' ) );
                if ( my $uv = $self->uv_bin ) {
                    $self->run_cmd( $uv, 'venv', $stage_dir ) or die "uv venv failed\n";
                    $self->run_cmd( $uv, 'pip', 'install', '--python', $vpy, $spec->name . "==$ver" ) or
                        die "uv pip install failed for '" . $spec->to_string . "'\n";
                }
                else {
                    my $py = $self->python_bin;
                    $self->run_cmd( $py, '-m', 'venv', $stage_dir ) or die "python -m venv failed\n";
                    $self->run_cmd( $vpy, '-m', 'pip', 'install', $spec->name . "==$ver" ) or
                        die "pip install failed for '" . $spec->to_string . "'\n";
                }
                return { bin_dirs => [ File::Spec->catdir( $stage_dir, $bin_sub ) ] };
            }
        );
    }
};
#
1;

=pod

=encoding utf-8

=head1 NAME

Xeno::Provider::Uv - PyPI package provider using uv or Python venv

=head1 SYNOPSIS

    xeno info uv::ruff
    xeno install pip::meson@^1.5

=head1 DESCRIPTION

Sandboxed provider for C<uv::> and C<pip::>. Queries PyPI JSON metadata (C<https://pypi.org/pypi/E<lt>pkgE<gt>/json>),
creates an isolated virtual environment inside L<Xeno::Store> using C<uv> (falling back to C<python3 -m venv> +
C<pip>), and exposes the environment's C<bin/> or Windows C<Scripts/> directory.

=head1 SEE ALSO

L<Xeno::Provider>

=cut
