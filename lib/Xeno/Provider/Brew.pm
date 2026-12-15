use v5.40;
use experimental qw[class builtin];
#
class Xeno::Provider::Brew v0.0.1 : isa(Xeno::Provider::System) {
    use Xeno::Provider ();
    use Xeno::Provider::System ();
    use Xeno::Spec             ();
    use Xeno::Util             ();
    #
    method id ()             {'brew'}
    method supported_oses () {qw[macosx linux]}

    method available () {
        return false unless $self->supports_os;
        defined $self->find_bin('brew');
    }

    method _info_attempts ($spec) {
        my $brew = $self->find_bin('brew') // return ();
        return ( [ $brew, 'info', '--json=v2', $spec->name ] );
    }

    method _parse_info ( $out, $spec ) {
        my $data;
        try { $data = Xeno::Util::decode_json( $out, utf8 => ( utf8::is_utf8($out) ? false : true ) ) } catch ($e) {
            return undef
        };
        return undef unless ref($data) eq 'HASH';
        my $entry = ( $data->{formulae} // [] )->[0] // ( $data->{casks} // [] )->[0] // return undef;
        my $ver   = $entry->{versions}{stable} // $entry->{version};
        return undef unless defined $ver && $ver =~ /\S/;
        return { version => $ver, description => $entry->{desc}, homepage => $entry->{homepage}, license => $entry->{license} };
    }

    method search ( $query, %opts ) {
        my $bin = $self->find_bin('brew') // return ();
        ( my $q = $query // '' ) =~ s/[*?]//g;
        my ( $out, $rc ) = $self->capture( $bin, 'search', $q );
        return () if $rc != 0 || $out !~ /\S/;
        my @hits;
        for my $line ( split /\r?\n/, $out ) {
            next if $line =~ /\A\s*==>/ || $line !~ /\S/;
            if ( $line =~ /\A([A-Za-z0-9_.\@-]+)\s*=\s*"([^"]+)"(?:\s*#\s*(.*))?/ ) {
                push @hits, { name => $1, version => $2, description => ( $3 // '' ), provider => 'brew', repo => 'homebrew' };
            }
            else {
                for my $tok ( split /\s+/, $line ) {
                    next if $tok eq '';
                    push @hits, { name => $tok, version => undef, description => '', provider => 'brew', repo => 'homebrew' };
                }
            }
        }
        return @hits;
    }
    method _install_bin  ($spec) { $self->find_bin('brew') }
    method _install_argv ($spec) { ( 'install', $spec->name ) }
};
#
1;

=pod

=encoding utf-8

=head1 NAME

Xeno::Provider::Brew - Homebrew package provider for macOS and Linux

=head1 SYNOPSIS

    xeno install brew::curl
    xeno search brew::sdl

=head1 DESCRIPTION

Adapter for Homebrew (C<brew::>), supported on C<macosx> and C<linux>. Queries formulae and casks via C<brew info
--json=v2>, searches via C<brew search>, and installs via C<brew install>. Host-only and explicit opt-in.

=head1 SEE ALSO

L<Xeno::Provider::System>, L<Xeno::Provider>

=cut
