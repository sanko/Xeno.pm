use v5.40;
use experimental qw[class builtin];
#
class Xeno::Provider::Vcpkg v0.0.1 : isa(Xeno::Provider) {
    use Xeno::ABI ();
    use Xeno::Provider ();
    use Xeno::Receipt  ();
    use Xeno::Spec     ();
    method id ()             {'vcpkg'}
    method supports_cross () {true}
    method available ()      { defined $self->find_bin('vcpkg') }

    method search ( $query, %opts ) {
        my $bin = $self->find_bin('vcpkg') // return ();
        ( my $q = $query // '' ) =~ s/[*?]//g;
        my ( $out, $rc ) = $self->capture( $bin, 'search', $q );
        return () if $rc != 0 || $out !~ /\S/;
        my @hits;
        for my $line ( split /\r?\n/, $out ) {
            next if $line =~ /\A\s*(?:The result|If your|---|#|\z)/i;
            if ( $line =~ /\A([A-Za-z0-9._+-]+)\s{2,}(\S+)\s{2,}(.+?)\s*\z/ ) {
                push @hits, { name => $1, version => $2, description => $3, provider => 'vcpkg', repo => 'vcpkg' };
            }
        }
        return @hits;
    }
    my sub vcpkg_triplet ( $spec, $abi ) {
        return $spec->name if $spec->name =~ /:/;
        return $spec->name unless defined $abi;
        return $spec->name . ':' . $abi->vcpkg_triplet;
    }

    method info ( $spec, %opts ) {
        $spec = Xeno::Spec->parse($spec) unless $spec isa Xeno::Spec;
        my $bin = $self->find_bin('vcpkg') // return undef;
        my ( $out, $rc ) = $self->capture( $bin, 'search', $spec->name );
        return undef if $rc != 0 || $out !~ /\S/;
        my ( $ver, $desc ) = $out =~ /\A\Q@{[$spec->name]}\E\s+(\S+)(?:\s+(.+))?/m;
        return undef unless defined $ver;
        return undef if $spec->has_version && !$spec->matches_version($ver);
        my $abi = $opts{abi} // Xeno::ABI->host_abi;
        return Xeno::Receipt->new(
            name        => $spec->name,
            version     => $ver,
            kind        => 'library',
            source      => 'sandbox',
            provider    => $self->id,
            abi_key     => $abi->abi_key('library'),
            description => $desc
        );
    }

    method install ( $spec, %opts ) {
        $spec = Xeno::Spec->parse($spec) unless $spec isa Xeno::Spec;
        my $bin  = $self->find_bin('vcpkg') // die "Provider 'vcpkg' is not available\n";
        my $abi  = $opts{abi}               // Xeno::ABI->host_abi;
        my $info = $self->info( $spec, %opts, abi => $abi, description => $info->description )
            // die "Package '" . $spec->to_string . "' is unavailable or fails version constraint in vcpkg\n";
        my $triplet = vcpkg_triplet( $spec, $abi );
        $self->run_cmd( $bin, 'install', $triplet ) or die "vcpkg failed to install '" . $spec->name . "'\n";
        return $info;
    }
};
#
1;

=pod

=encoding utf-8

=head1 NAME

Xeno::Provider::Vcpkg - Microsoft vcpkg C/C++ package provider

=head1 SYNOPSIS

    xeno search vcpkg::zlib
    xeno install vcpkg::fmt@^11.0

=head1 DESCRIPTION

Adapter for C<vcpkg> (C<vcpkg::>). Searches ports via C<vcpkg search>, maps target L<Xeno::ABI> to vcpkg triplets via
L<Xeno::ABI/vcpkg_triplet( )> (unless an explicit C<pkg:triplet> is provided), and installs via C<vcpkg install>.

=head1 SEE ALSO

L<Xeno::Provider>, L<Xeno::ABI>

=cut
