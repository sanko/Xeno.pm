use v5.40;
use experimental qw[class builtin];
#
class Xeno::Provider::Winget v0.0.1 : isa(Xeno::Provider::System) {
    use Xeno::Provider ();
    use Xeno::Provider::System ();
    use Xeno::Spec             ();
    #
    method id ()             {'winget'}
    method supported_oses () {qw[windows]}

    method available () {
        return false unless $self->supports_os;
        defined $self->find_bin('winget');
    }
    my sub id_flags ($name) {
        return $name =~ /\./ ? ( '--exact', '--id' ) : ();
    }

    method _info_attempts ($spec) {
        my $bin = $self->find_bin('winget') // return ();
        return ( [ $bin, 'show', '--accept-source-agreements', id_flags( $spec->name ), $spec->name ] );
    }

    method _parse_info ( $out, $spec ) {
        $out =~ s/\r\n/\n/g;
        my ($ver) = $out =~ /^\s*Version:\s*(\S+)/m;
        return undef unless defined $ver;
        my ($desc) = $out =~ /^\s*Description:\s*(.+)/m;
        my ($home) = $out =~ /^\s*Homepage:\s*(\S+)/m;
        my ($auth) = $out =~ /^\s*(?:Publisher|Author):\s*(.+)/m;
        my ($lic)  = $out =~ /^\s*License:\s*(.+)/m;
        return {
            version     => $ver,
            kind        => 'binary',
            description => $desc,
            homepage    => $home,
            license     => $lic,
            authors     => ( defined($auth) && $auth ne '' ? [$auth] : [] )
        };
    }
    method _install_bin ($spec) { $self->find_bin('winget') }

    method _install_argv ($spec) {
        my @id   = id_flags( $spec->name );
        my @argv = ( 'install', '--accept-package-agreements', '--accept-source-agreements', '--silent', @id, $spec->name );
        push @argv, '--version', $spec->version_string if $spec->has_version;
        return @argv;
    }
};
#
1;

=pod

=encoding utf-8

=head1 NAME

Xeno::Provider::Winget - Windows Package Manager (winget) provider

=head1 SYNOPSIS

    xeno install winget::Kitware.CMake

=head1 DESCRIPTION

Adapter for Windows C<winget> (C<winget::>). Automatically passes C<--exact --id> for dotted package identifiers,
queries C<winget show>, and installs silently with C<--accept-package-agreements --accept-source-agreements --silent>
(pinning C<--version> when specified).

=head1 SEE ALSO

L<Xeno::Provider::Scoop>, L<Xeno::Provider::System>, L<Xeno::Provider>

=cut
