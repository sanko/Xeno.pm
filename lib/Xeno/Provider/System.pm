use v5.40;
use experimental qw[class builtin];
#
# Base class for host package-manager providers. Concrete subclasses supply the
# query/install command lines and a small parser for the manager's output.
#
class Xeno::Provider::System v0.0.1 : isa(Xeno::Provider) {
    use Xeno::Receipt ();
    use Xeno::Spec ();
    #
    method is_system_mutating () {true}
    method supports_cross ()     {false}
    #
    # Hooks implemented by subclasses.
    method _info_attempts ($spec)         { () }
    method _parse_info    ( $out, $spec ) {undef}
    method _install_bin   ($spec)         {undef}
    method _install_argv  ($spec)         { () }
    #
    method _supports_target (%opts) {
        return $self->supports_os( $opts{abi} ? $opts{abi}->os : undef );
    }
    #
    method info ( $spec, %opts ) {
        $spec = Xeno::Spec->parse($spec) unless $spec isa Xeno::Spec;
        return undef                     unless $self->_supports_target(%opts);
        for my $attempt ( $self->_info_attempts($spec) ) {
            my ( $bin, @argv ) = @$attempt;
            next unless defined $bin;
            my ( $out, $rc ) = $self->capture( $bin, @argv );
            next if $rc != 0 || $out !~ /\S/;
            my $meta = $self->_parse_info( $out, $spec );
            next unless ref($meta) eq 'HASH';
            my $ver = $meta->{version};
            next unless defined $ver && $ver =~ /\S/;

            if ( $spec->has_version ) {
                my $norm = $self->normalize_version($ver);
                next unless defined $norm && $spec->matches_version($norm);
            }
            my %fields = map { exists $meta->{$_} ? ( $_ => $meta->{$_} ) : () } qw[kind env description homepage license authors metadata];
            $fields{abi} = $opts{abi} if defined $opts{abi};
            return $self->system_receipt( $spec->name, $ver, %fields );
        }
        return undef;
    }
    #
    method install ( $spec, %opts ) {
        $spec = Xeno::Spec->parse($spec) unless $spec isa Xeno::Spec;
        my $info = $self->info( $spec, %opts )
            // die "Package '" . $spec->to_string . "' is unavailable or fails its version constraint via " . $self->id . "\n";
        my $bin  = $self->_install_bin($spec) // die "Provider '" . $self->id . "' is not available\n";
        my @argv = $self->_install_argv($spec);
        $self->run_cmd( $self->sudo_prefix, $bin, @argv ) or die "Provider '" . $self->id . "' failed to install '" . $spec->name . "'\n";
        require Xeno::Probe;
        my $probe  = Xeno::Probe->new( defined( $opts{abi} ) ? ( target_abi => $opts{abi} ) : () );
        my $probed = eval { $probe->probe( $spec->name, kind => $info->kind ) };

        if ( defined $probed ) {
            return Xeno::Receipt->new(
                %{ $probed->to_hash },
                provider    => $self->id,
                version     => $probed->version     // $info->version,
                description => $probed->description // $info->description,
                homepage    => $probed->homepage    // $info->homepage,
                license     => $probed->license     // $info->license,
                authors     => [ ( $probed->authors ) ? $probed->authors : $info->authors ]
            );
        }
        return $info;
    }

    # Small parsing helpers shared by subclasses.
    my sub first_version ( $out, $label ) {
        return undef unless defined $out;
        my $re = qr/^\s*\Q$label\E\s*:\s*(\S+)/m;
        my ($v) = $out =~ $re;
        return $v;
    }

    method capture_version ( $out, $label = 'Version' ) {
        return first_version( $out, $label );
    }
};
#
1;

=pod

=encoding utf-8

=head1 NAME

Xeno::Provider::System - Base class for host OS package-manager providers

=head1 DESCRIPTION

C<Xeno::Provider::System> provides the shared execution and version-matching skeleton for host-mutating OS package
managers. Subclasses inherit C<is_system_mutating =E<gt> true>, C<supports_cross =E<gt> false>, C<sudo> privilege
prefixing, and distro version normalization via L<Xeno::Version/normalize_distro( $str )>.

=head1 SUBCLASS HOOKS

=over

=item * C<_info_attempts($spec)> - Returns list of C<[ $bin, @argv ]> query commands to try.

=item * C<_parse_info($out, $spec)> - Parses command output into C<< { version => $ver, kind => ..., env => {...} } >>.

=item * C<_install_bin($spec)> / C<_install_argv($spec)> - Executable and arguments for host installation.

=back

=head1 SEE ALSO

L<Xeno::Provider>, L<Xeno::Provider::Apt>, L<Xeno::Provider::Brew>, L<Xeno::Provider::Pacman>

=cut
