use v5.40;
use experimental qw[class builtin];
#
class Xeno::Provider::Yum v0.0.1 : isa(Xeno::Provider::Dnf) {
    use Xeno::Provider ();
    use Xeno::Provider::Dnf ();
    #
    method id () {'yum'}

    method dnf_bin () {
        return $self->bin_path if defined $self->bin_path && $self->bin_path ne '';
        return $self->find_bin('yum') // $self->find_bin('dnf');
    }
};
#
1;

=pod

=encoding utf-8

=head1 NAME

Xeno::Provider::Yum - Legacy RHEL/CentOS YUM package provider

=head1 SYNOPSIS

    xeno install yum::zlib-devel

=head1 DESCRIPTION

Subclass of L<Xeno::Provider::Dnf> registered as C<yum::>, preferring C<yum> over C<dnf> on C<linux>.

=head1 SEE ALSO

L<Xeno::Provider::Dnf>, L<Xeno::Provider::System>

=cut
