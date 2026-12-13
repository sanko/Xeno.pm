use v5.40;
use experimental qw[class builtin];
#
class Xeno::Provider::Pacman v0.0.1 : isa(Xeno::Provider::System) {
    use Xeno::Provider ();
    use Xeno::Provider::System ();
    use Xeno::Spec             ();
    #
    method id ()             {'pacman'}
    method supported_oses () {qw[linux windows]}

    method available () {
        return false unless $self->supports_os;
        defined $self->find_bin('pacman');
    }

    method _info_attempts ($spec) {
        my $bin = $self->find_bin('pacman') // return ();
        return ( [ $bin, '-Q', $spec->name ], [ $bin, '-Si', $spec->name ] );
    }

    method _parse_info ( $out, $spec ) {
        my $ver;
        if ( my ($v) = $out =~ /^\s*Version\s*:\s*(\S+)/m ) {
            $ver = $v;
        }
        elsif ( my ($v2) = $out =~ /^\Q@{[ $spec->name ]}\E\s+(\S+)/m ) {
            $ver = $v2;
        }
        return undef unless defined $ver;
        my ($desc) = $out =~ /^\s*Description\s*:\s*(.+)/m;
        my ($home) = $out =~ /^\s*URL\s*:\s*(\S+)/m;
        my ($lic)  = $out =~ /^\s*Licenses\s*:\s*(.+)/m;
        return { version => $ver, description => $desc, homepage => $home, license => $lic };
    }
    method _install_bin  ($spec) { $self->find_bin('pacman') }
    method _install_argv ($spec) { ( '-S', '--noconfirm', $spec->name ) }
};
#
1;

=pod

=encoding utf-8

=head1 NAME

Xeno::Provider::Pacman - Arch Linux and MSYS2 Pacman package provider

=head1 SYNOPSIS

    xeno install pacman::zlib
    xeno info pacman::mingw-w64-x86_64-SDL3

=head1 DESCRIPTION

Adapter for C<pacman> (C<pacman::>) on C<linux> and C<windows> (MSYS2). Queries local packages via C<pacman -Q> and
falls back to sync repositories via C<pacman -Si>, installing with C<pacman -S --noconfirm>.

=head1 SEE ALSO

L<Xeno::Provider::System>, L<Xeno::Provider>

=cut
