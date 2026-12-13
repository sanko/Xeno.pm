use v5.40;
use experimental qw[class builtin];
#
class Xeno::Provider::Zypper v0.0.1 : isa(Xeno::Provider::System) {
    use Xeno::Provider ();
    use Xeno::Provider::System ();
    use Xeno::Spec             ();
    #
    method id ()             {'zypper'}
    method supported_oses () {qw[linux]}

    method available () {
        return false unless $self->supports_os;
        defined $self->find_bin('zypper');
    }

    method _info_attempts ($spec) {
        my $bin = $self->find_bin('zypper') // return ();
        return ( [ $bin, 'info', $spec->name ] );
    }

    method _parse_info ( $out, $spec ) {
        my ($ver) = $out =~ /^\s*Version\s*:\s*(\S+)/m;
        return undef unless defined $ver;
        my ($sum)  = $out =~ /^\s*Summary\s*:\s*(.+)/m;
        my ($home) = $out =~ /^\s*Homepage\s*:\s*(\S+)/m;
        my ($lic)  = $out =~ /^\s*License\s*:\s*(.+)/m;
        return { version => $ver, description => $sum, homepage => $home, license => $lic };
    }
    method _install_bin  ($spec) { $self->find_bin('zypper') }
    method _install_argv ($spec) { ( 'install', '-y', $spec->name ) }
};
#
1;

=pod

=encoding utf-8

=head1 NAME

Xeno::Provider::Zypper - openSUSE Zypper package provider

=head1 SYNOPSIS

    xeno install zypper::libpng16-devel

=head1 DESCRIPTION

Adapter for C<zypper> (C<zypper::>) on C<linux>. Queries C<zypper info> and installs via C<zypper install -y>.

=head1 SEE ALSO

L<Xeno::Provider::System>, L<Xeno::Provider>

=cut
