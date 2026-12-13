use v5.40;
use experimental qw[class builtin];
class Xeno::Provider::Go v0.0.1 : isa(Xeno::Provider) {
    use File::Path qw[make_path];
    use File::Spec     ();
    use Xeno::ABI      ();
    use Xeno::Provider ();
    use Xeno::Receipt  ();
    use Xeno::Spec     ();
    use Xeno::Version  ();
    method id ()             {'go'}
    method supports_cross () {true}
    method available ()      { defined $self->find_bin('go') }
    my sub go_env_for ($abi) {
        return () unless defined $abi;
        my %os_map   = ( linux => 'linux', windows => 'windows', macosx => 'darwin', freebsd => 'freebsd' );
        my %arch_map = ( x64   => 'amd64', a64     => 'arm64',   x86    => '386',    a32     => 'arm' );
        my %env;
        $env{GOOS}   = $os_map{ $abi->os }     // $abi->os;
        $env{GOARCH} = $arch_map{ $abi->arch } // $abi->arch;
        return %env;
    }

    method info ( $spec, %opts ) {
        $spec = Xeno::Spec->parse($spec) unless $spec isa Xeno::Spec;
        my $bin = $self->find_bin('go') // return undef;
        my $mod = $spec->name;
        my $abi = $opts{abi} // Xeno::ABI->host_abi;
        if ( $spec->has_version && $spec->version->is_ref ) {
            return Xeno::Receipt->new(
                name     => $mod,
                version  => $spec->version->git_ref,
                kind     => 'binary',
                source   => 'sandbox',
                provider => $self->id,
                abi_key  => $abi->abi_key('binary'),
                homepage => "https://$mod",
                metadata => { go_tag => $spec->version->git_ref }
            );
        }
        my ( $out, $rc ) = $self->capture( $bin, 'list', '-m', '-versions', $mod );
        return undef if $rc != 0 || $out !~ /\S/;
        my ( undef, @tags ) = split /\s+/, trim($out);
        if ( !@tags ) {
            my ( $lout, $lrc ) = $self->capture( $bin, 'list', '-m', $mod . '@latest' );
            return undef if $lrc != 0;
            if ( $lout =~ /\A\S+\s+(\S+)/ ) {
                push @tags, $1;
            }
        }
        return undef unless @tags;
        my @compat;
        for my $tag (@tags) {
            ( my $clean = $tag ) =~ s/\A[vV](?=\d)//;
            if ( !$spec->has_version || $spec->matches_version($clean) ) {
                push @compat, { raw => $tag, clean => $clean };
            }
        }
        return undef unless @compat;
        my ($best) = sort { Xeno::Version::compare( $b->{clean}, $a->{clean} ) } @compat;
        return Xeno::Receipt->new(
            name     => $mod,
            version  => $best->{clean},
            kind     => 'binary',
            source   => 'sandbox',
            provider => $self->id,
            abi_key  => $abi->abi_key('binary'),
            homepage => "https://$mod",
            metadata => { go_tag => $best->{raw} }
        );
    }

    method install ( $spec, %opts ) {
        $spec = Xeno::Spec->parse($spec) unless $spec isa Xeno::Spec;
        my $bin  = $self->find_bin('go') // die "Provider 'go' is not available\n";
        my $abi  = $opts{abi}            // Xeno::ABI->host_abi;
        my $host = Xeno::ABI->host_abi;
        my $info = $self->info( $spec, %opts, abi => $abi ) // die "Go module '" . $spec->to_string . "' not found\n";
        my $tag  = $info->metadata->{go_tag} // $info->env->{XENO_GO_TAG} // ( 'v' . $info->version );
        return $self->install_staged(
            name        => $spec->name,
            version     => $info->version,
            kind        => 'binary',
            abi         => $abi,
            options     => $spec->options,
            recipe_hash => "go:$tag",
            homepage    => $info->homepage,
            metadata    => { go_tag => $tag },
            builder     => sub ($work) {
                my $stage_dir = $work->{stage};
                my $bin_dir   = File::Spec->catdir( $stage_dir, 'bin' );
                make_path($bin_dir);
                my %extra = ( GOBIN => $bin_dir );
                if ( $abi->is_cross($host) ) {
                    %extra = ( %extra, go_env_for($abi) );
                }
                local %ENV = ( %ENV, %extra );
                $self->run_cmd( $bin, 'install', $spec->name . '@' . $tag ) or die "go install failed for '" . $spec->to_string . "'\n";
                return { bin_dirs => [$bin_dir] };
            }
        );
    }
};
#
1;

=pod

=encoding utf-8

=head1 NAME

Xeno::Provider::Go - Go module binary provider

=head1 SYNOPSIS

    xeno info go::github.com/junegunn/fzf
    xeno install go::github.com/junegunn/fzf@^0.55

=head1 DESCRIPTION

Sandboxed provider for Go CLI tools (C<go::>). Queries module tags via C<go list -m -versions> (supporting SemVer
ranges and C<#ref> pins), sets C<GOBIN> plus C<GOOS>/C<GOARCH> for cross-compilation, and promotes installed binaries
into L<Xeno::Store>.

=head1 SEE ALSO

L<Xeno::Provider>, L<Xeno::ABI>

=cut
