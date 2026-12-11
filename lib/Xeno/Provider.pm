use v5.40;
use experimental qw[class builtin];
#
class Xeno::Provider v0.0.1 {
    use File::Spec ();
    use Xeno::Util ();
    #
    field $cmd_runner  : param = undef;
    field $bin_path    : param : reader = undef;
    field $store       : param : reader = undef;
    field $fetch       : param : reader = undef;
    field $http_client : param : reader = undef;
    ADJUST {
        $store //= do { require Xeno::Store; Xeno::Store->new };
        $fetch //= do { require Xeno::Fetch; Xeno::Fetch->new };
        $http_client //= do { require HTTP::Tiny; HTTP::Tiny->new( verify_SSL => 1, timeout => 20 ) };
    }
    #
    my sub norm_os_name ($raw) {
        my $o = lc( $raw // $^O );
        return 'windows' if $o eq 'mswin32' || $o eq 'win32';
        return 'macosx'  if $o eq 'darwin';
        return $o;
    }
    #
    method id ()                    { die "Provider subclass must implement id()\n" }
    method is_system_mutating ()    {false}
    method supports_cross ()        {false}
    method available ()             {false}
    method search ( $query, %opts ) { () }
    method info    ( $spec, %opts ) {undef}
    method install ( $spec, %opts ) { die $self->id . " does not implement install()\n" }
    #
    method find_bin ($bin) {
        return $bin_path if defined $bin_path && $bin_path ne '';
        return Xeno::Util::find_bin( $bin, $^O );
    }
    #
    method capture (@cmd) {
        if ( ref($cmd_runner) eq 'CODE' ) {
            return $cmd_runner->( 'capture', \@cmd );
        }
        open my $old_err, '>&', \*STDERR;
        open STDERR,      '>',  File::Spec->devnull;
        my $ok = open my $fh, '-|', @cmd;
        open STDERR, '>&', $old_err if $old_err;
        return ( '', -1 ) unless $ok;
        local $/;
        my $out = <$fh> // '';
        close $fh;
        return ( $out, $? >> 8 );
    }
    #
    method run_cmd (@cmd) {
        if ( ref($cmd_runner) eq 'CODE' ) {
            return $cmd_runner->( 'run', \@cmd );
        }
        return system(@cmd) == 0;
    }
    #
    method supported_oses () { () }
    method supports_os ( $target_os = undef ) {
        my @allowed = $self->supported_oses;
        return true unless @allowed;
        my $check = norm_os_name( $target_os // $^O );
        return ( grep { $_ eq $check } @allowed ) ? true : false;
    }

    # --- Shared helpers for concrete providers -----------------------------

    method trim_text ($s) {
        return undef unless defined $s;
        $s =~ s/\A\s+|\s+\z//gr;
    }

    # Run a system package manager through sudo when not already root.
    method sudo_prefix () {
        return $> == 0 ? () : ( $self->find_bin('sudo') // () );
    }

    # First executable that exists on PATH from a preference list.
    method find_tool (@names) {
        for my $name (@names) {
            my $bin = $self->find_bin($name);
            return $bin if defined $bin;
        }
        return undef;
    }

    method normalize_version ($raw) {
        require Xeno::Version;
        return undef unless defined $raw && $raw =~ /\S/;
        return Xeno::Version->normalize_distro($raw) // $raw;
    }

    method system_receipt ( $name, $version, %fields ) {
        require Xeno::Receipt;
        my %args = (
            %fields,
            name     => $name,
            version  => $version,
            kind     => ( $fields{kind} // 'library' ),
            source   => 'system',
            provider => $self->id
        );
        return Xeno::Receipt->new(%args);
    }

    # Stage a sandboxed install and promote it into the store.
    # %args: name, version, kind, abi, provider, recipe_hash, options,
    #        builder => sub ($work) { ... returns receipt field hashref ... }
    method install_staged (%args) {
        require Xeno::ABI;
        require Xeno::Receipt;
        my $name    = $args{name}    // die "install_staged requires 'name'\n";
        my $version = $args{version} // '0.0.0';
        my $kind    = $args{kind}    // 'library';
        my $abi     = $args{abi}     // Xeno::ABI->host_abi;
        my $provider = $args{provider} // $self->id;
        my $options  = $args{options}  // {};
        my $recipe_hash = $args{recipe_hash} // "provider:$provider";
        my $builder     = $args{builder} // die "install_staged requires a 'builder' callback\n";

        my $digest = $self->store->compute_digest(
            name        => $name,
            version     => $version,
            kind        => $kind,
            recipe_hash => $recipe_hash,
            abi         => $abi,
            options     => $options
        );
        if ( my $existing = $self->store->find_by_digest($digest) ) {
            return $existing;
        }
        my $work   = $self->store->prepare_work($digest);
        my $stage  = $work->{stage};
        my $fields = $builder->($work);
        die "install_staged builder must return a HASH ref\n" unless ref($fields) eq 'HASH';
        my $receipt = Xeno::Receipt->new(
            name        => $name,
            version     => $version,
            kind        => $kind,
            source      => 'sandbox',
            provider    => $provider,
            abi_key     => $abi->abi_key($kind),
            digest      => $digest,
            prefix      => $stage,
            recipe_hash => $recipe_hash,
            options     => $options,
            %$fields
        );
        return $self->store->promote( $stage, $receipt );
    }
};
#
1;
