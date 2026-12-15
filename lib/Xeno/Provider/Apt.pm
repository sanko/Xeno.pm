use v5.40;
use experimental qw[class builtin];
#
class Xeno::Provider::Apt v0.0.1 : isa(Xeno::Provider::System) {
    use Xeno::Provider ();
    use Xeno::Provider::System ();
    use Xeno::Spec             ();
    #
    method id ()             {'apt'}
    method supported_oses () {qw[linux android]}

    method available () {
        return false unless $self->supports_os;
        defined( $self->find_bin('apt-cache') ) && defined( $self->find_bin('apt-get') );
    }

    method _info_attempts ($spec) {
        my $cache = $self->find_bin('apt-cache') // return ();
        return ( [ $cache, 'show', $spec->name ] );
    }

    method _parse_info ( $out, $spec ) {
        my ($ver) = $out =~ /^\s*Version\s*:\s*(\S+)/m;
        return undef unless defined $ver;
        my ($desc) = $out =~ /^\s*Description(?:-[a-z]+)?\s*:\s*(.+)/m;
        my ($home) = $out =~ /^\s*Homepage\s*:\s*(\S+)/m;
        my ($auth) = $out =~ /^\s*Maintainer\s*:\s*(.+)/m;
        return { version => $ver, description => $desc, homepage => $home, authors => ( defined($auth) && $auth ne '' ? [$auth] : [] ) };
    }
    method _install_bin  ($spec) { $self->find_bin('apt-get') }
    method _install_argv ($spec) { ( 'install', '-y', $spec->name ) }
};
#
1;

=pod

=encoding utf-8

=head1 NAME

Xeno::Provider::Apt - Debian, Ubuntu, and Termux APT package provider

=head1 SYNOPSIS

    xeno install apt::zlib1g-dev
    xeno info apt::libcurl4-openssl-dev

=head1 DESCRIPTION

Adapter for C<apt-cache> / C<apt-get> (C<apt::>), supported on C<linux> and C<android> (Termux). Requires both
C<apt-cache> and C<apt-get> on C<PATH>. Normalizes Debian epoch/dfsg/Ubuntu revisions against version constraints and
invokes C<apt-get install -y> (with C<sudo> when non-root). Host-only and explicit opt-in.

=head1 SEE ALSO

L<Xeno::Provider::System>, L<Xeno::Provider>

=cut
