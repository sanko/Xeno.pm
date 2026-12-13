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
        my ($ver) = $out =~ /^\s*Version\s*:\s*(\S+)/m;
        return undef unless defined $ver;
        my ($home) = $out =~ /^\s*Homepage\s*:\s*(\S+)/m;
        return { version => $ver, kind => 'binary', env => ( $home ? { XENO_HOMEPAGE => $home } : {} ) };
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
