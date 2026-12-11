use v5.40;
use experimental qw[class builtin];
#
class Xeno::Provider::Pacman v0.0.1 : isa(Xeno::Provider::System) {
    use Xeno::Provider ();
    use Xeno::Provider::System ();
    use Xeno::Spec ();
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
        if ( my ($ver) = $out =~ /^\s*Version\s*:\s*(\S+)/m ) {
            return { version => $ver };
        }
        # pacman -Q output: "pkgname 1:1.3.1-1"
        if ( my ($ver) = $out =~ /^\Q$spec->name\E\s+(\S+)/m ) {
            return { version => $ver };
        }
        return undef;
    }
    method _install_bin ($spec)  { $self->find_bin('pacman') }
    method _install_argv ($spec) { ( '-S', '--noconfirm', $spec->name ) }
};
#
1;
