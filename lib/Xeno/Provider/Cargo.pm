use v5.40;
use experimental qw[class builtin];
class Xeno::Provider::Cargo v0.0.1 : isa(Xeno::Provider) {
    use File::Path qw[make_path];
    use File::Spec     ();
    use Xeno::ABI      ();
    use Xeno::Provider ();
    use Xeno::Receipt  ();
    use Xeno::Spec     ();
    use Xeno::Version  ();
    #
    method id ()             {'cargo'}
    method supports_cross () {true}
    method available ()      { defined $self->find_bin('cargo') }
    #
    my sub rust_triple_for ($abi) {
        return undef unless defined $abi;
        my %arch_map = ( x64 => 'x86_64', a64 => 'aarch64', x86 => 'i686', a32 => 'armv7' );
        my $arch     = $arch_map{ $abi->arch } // $abi->arch;
        my $os       = $abi->os;
        my $crt      = $abi->libc // 'gnu';
        return "$arch-unknown-linux-$crt"                                            if $os eq 'linux';
        return ( $crt eq 'msvc' ? "$arch-pc-windows-msvc" : "$arch-pc-windows-gnu" ) if $os eq 'windows';
        return "$arch-apple-darwin"                                                  if $os =~ /\A(?:macosx|darwin)\z/;
        return "$arch-unknown-$os";
    }

    method info ( $spec, %opts ) {
        $spec = Xeno::Spec->parse($spec) unless $spec isa Xeno::Spec;
        my $bin = $self->find_bin('cargo') // return undef;
        my $pkg = $spec->name;
        my ( $out, $rc ) = $self->capture( $bin, 'search', '--limit', '5', $pkg );
        my @found;
        if ( $rc == 0 ) {
            while ( $out =~ /^\Q$pkg\E\s*=\s*"([^"]+)"/mg ) {
                push @found, $1;
            }
        }
        my @compat = grep { !$spec->has_version || $spec->matches_version($_) } @found;
        my ($best) = sort { Xeno::Version::compare( $b, $a ) } @compat;
        if ( !defined($best) && $spec->has_version && $spec->version_string =~ /\A=?(\d+\.\d+\.\d+(?:-[A-Za-z0-9._-]+)?)\z/ ) {
            $best = $1;
        }
        return undef unless defined $best;
        my $abi = $opts{abi} // Xeno::ABI->host_abi;
        return Xeno::Receipt->new(
            name     => $pkg,
            version  => $best,
            kind     => 'binary',
            source   => 'sandbox',
            provider => $self->id,
            abi_key  => $abi->abi_key('binary')
        );
    }

    method search ( $query, %opts ) {
        my $bin = $self->find_bin('cargo') // return ();
        ( my $q = $query // '' ) =~ s/[*?]//g;
        my ( $out, $rc ) = $self->capture( $bin, 'search', '--limit', '15', $q );
        return () if $rc != 0 || $out !~ /\S/;
        my @hits;
        for my $line ( split /\r?\n/, $out ) {
            if ( $line =~ /\A([A-Za-z0-9_-]+)\s*=\s*"([^"]+)"(?:\s*#\s*(.*))?/ ) {
                push @hits, { name => $1, version => $2, description => ( $3 // '' ), provider => 'cargo', repo => 'crates.io' };
            }
        }
        return @hits;
    }

    method install ( $spec, %opts ) {
        $spec = Xeno::Spec->parse($spec) unless $spec isa Xeno::Spec;
        my $bin  = $self->find_bin('cargo') // die "Provider 'cargo' is not available\n";
        my $abi  = $opts{abi}               // Xeno::ABI->host_abi;
        my $host = Xeno::ABI->host_abi;
        my $info = $self->info( $spec, %opts, abi => $abi ) // die "Package '" . $spec->to_string . "' not found in cargo\n";
        my $ver  = $info->version;
        return $self->install_staged(
            name        => $spec->name,
            version     => $ver,
            kind        => 'binary',
            abi         => $abi,
            options     => $spec->options,
            recipe_hash => "cargo:$ver",
            builder     => sub ($work) {
                my $stage_dir = $work->{stage};
                make_path( File::Spec->catdir( $stage_dir, 'bin' ) );
                my @cmd = ( $bin, 'install', $spec->name, '--version', $ver, '--root', $stage_dir );
                if ( $abi->is_cross($host) ) {
                    push @cmd, '--target', rust_triple_for($abi);
                }
                $self->run_cmd(@cmd) or die "cargo install failed for '" . $spec->to_string . "'\n";
                return { bin_dirs => [ File::Spec->catdir( $stage_dir, 'bin' ) ] };
            }
        );
    }
} 1;

=pod

=encoding utf-8

=head1 NAME

Xeno::Provider::Cargo - Rust crates.io binary provider

=head1 SYNOPSIS

    xeno search cargo::ripgrep
    xeno install cargo::ripgrep@^14.0

=head1 DESCRIPTION

Sandboxed provider for Rust binary crates via C<cargo> (C<cargo::>). Queries C<cargo search>, maps cross-compile
targets to Rust triples (e.g. C<x86_64-unknown-linux-gnu>, C<aarch64-pc-windows-msvc>), and stages C<cargo install
--root> builds into L<Xeno::Store>.

=head1 SEE ALSO

L<Xeno::Provider>, L<Xeno::ABI>

=cut
