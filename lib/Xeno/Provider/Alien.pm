use v5.40;
use experimental qw[class builtin];
#
class Xeno::Provider::Alien v0.0.1 : isa(Xeno::Provider) {
    use File::Spec ();
    use HTTP::Tiny     ();
    use Xeno::ABI      ();
    use Xeno::Provider ();
    use Xeno::Receipt  ();
    use Xeno::Spec     ();
    use Xeno::Util     ();
    use Xeno::Version  ();
    my $METACPAN_SEARCH_URL
        = 'https://fastapi.metacpan.org/v1/release/_search' .
        '?q=status:latest+AND+distribution:Alien-*' .
        '&_source=distribution,version,abstract&size=500';
    field $include_inc : param = true;
    field $offline     : param = undef;
    ADJUST {
        $offline //= ( $ENV{XENO_OFFLINE} ? true : false );
    }
    method id ()                 {'alien'}
    method is_system_mutating () {false}
    method supports_cross ()     {false}
    method available ()          {true}
    my sub split_flags ($str) {
        return () unless defined $str && $str =~ /\S/;
        my @tokens;
        my $cur    = '';
        my $in_tok = false;
        my $quote  = undef;
        my $len    = length($str);
        for ( my $i = 0; $i < $len; $i++ ) {
            my $ch = substr( $str, $i, 1 );
            if ( defined $quote ) {
                if ( $ch eq $quote ) {
                    $quote = undef;
                }
                else {
                    $cur .= $ch;
                }
                $in_tok = true;
            }
            elsif ( $ch eq '"' || $ch eq "'" ) {
                $quote  = $ch;
                $in_tok = true;
            }
            elsif ( $ch =~ /\s/ ) {
                if ($in_tok) {
                    push @tokens, $cur;
                    $cur    = '';
                    $in_tok = false;
                }
            }
            else {
                $cur .= $ch;
                $in_tok = true;
            }
        }
        push @tokens, $cur if $in_tok;
        return @tokens;
    }
    my sub compile_search_re ($query) {
        my $s = $query // '';
        $s =~ s/\AAlien(?:::|-)//i;
        $s =~ s/::/-/g;
        return ( qr//, false ) if $s eq '';
        if ( $s =~ /[*?]/ ) {
            my $re = '';
            for my $ch ( split //, $s ) {
                if    ( $ch eq '*' ) { $re .= '.*' }
                elsif ( $ch eq '?' ) { $re .= '.' }
                else                 { $re .= quotemeta($ch) }
            }
            return ( qr/\A$re\z/i, true );
        }
        return ( qr/\Q$s\E/i, false );
    }
    my sub resolve_alien_module ($name) {
        my @candidates = $name =~ /\AAlien::/ ? ($name) : ("Alien::$name");
        if ( $name !~ /::/ && $name =~ /\A[a-z]/ ) {
            push @candidates, 'Alien::' . ucfirst($name);
        }
        for my $mod (@candidates) {
            my $loaded = true;
            try { builtin::load_module($mod) } catch ($e) {
                $loaded = false;
            };
            return $mod if $loaded && $mod->can('cflags') && $mod->can('libs');
        }
        return undef;
    }

    method _scan_local_inc ($re) {
        my %seen;
        my @hits;
        for my $inc (@INC) {
            next if !defined($inc) || ref($inc);
            my $adir = File::Spec->catdir( $inc, 'Alien' );
            next unless -d $adir;
            opendir my $dh, $adir or next;
            my @files = sort grep { /\.pm\z/ && -f File::Spec->catfile( $adir, $_ ) } readdir $dh;
            closedir $dh;
            for my $f (@files) {
                ( my $short = $f ) =~ s/\.pm\z//;
                next if $short eq 'Base' || $short eq 'Build' || $short eq 'Role';
                next unless $short =~ $re;
                next if $seen{ lc($short) }++;
                my $ver;
                my $mod = "Alien::$short";
                my $ok  = true;
                try { builtin::load_module($mod) } catch ($e) {
                    $ok = false;
                };
                if ($ok) {
                    my $v;
                    try {
                        $v = $mod->version if $mod->can('version');
                    }
                    catch ($e) {
                        try { $v = $mod->new->version if $mod->can('new') && $mod->can('version') } catch ($e2) {
                        };
                    }
                    if ( !defined $v && $mod->can('VERSION') ) {
                        try { $v = $mod->VERSION } catch ($e) {
                        };
                    }
                    $ver = defined($v) && $v =~ /\S/ ? trim("$v") : undef;
                }
                push @hits,
                    {
                    name        => $short,
                    version     => $ver,
                    description => "Alien::$short (installed locally)",
                    provider    => $self->id,
                    repo        => 'local-alien'
                    };
            }
        }
        return @hits;
    }

    method search ( $query, %opts ) {
        my ( $re, $is_glob ) = compile_search_re($query);
        my @hits;
        my %seen;

        # Local @INC scan (works even offline)
        if ( $opts{include_inc} // $include_inc ) {
            for my $h ( $self->_scan_local_inc($re) ) {
                $seen{ lc( $h->{name} ) } = true;
                push @hits, $h;
            }
        }

        # MetaCPAN FastAPI query across all CPAN Alien-* releases
        if ( !$offline && !$opts{local_only} ) {
            my $res = $self->http_client->get(
                $METACPAN_SEARCH_URL,
                {   headers => {
                        'Accept'     => 'application/json',
                        'User-Agent' => sprintf( 'Xeno %s (Perl v%vd)', $Xeno::VERSION // our $VERSION // '0.0.1', $^V )
                    }
                }
            );
            if ( $res->{success} && defined $res->{content} ) {
                my $data;
                try { $data = Xeno::Util::decode_json( $res->{content}, utf8 => true ) } catch ($e) {
                    $data = undef;
                };
                if ( ref($data) eq 'HASH' && ref( $data->{hits} ) eq 'HASH' && ref( $data->{hits}{hits} ) eq 'ARRAY' ) {
                    for my $entry ( $data->{hits}{hits}->@* ) {
                        my $src  = $entry->{_source} // $entry->{fields} // next;
                        my $dist = ref( $src->{distribution} ) eq 'ARRAY' ? $src->{distribution}[0] : $src->{distribution};
                        my $ver  = ref( $src->{version} ) eq 'ARRAY'      ? $src->{version}[0]      : $src->{version};
                        my $abs  = ref( $src->{abstract} ) eq 'ARRAY'     ? $src->{abstract}[0]     : $src->{abstract};
                        next unless defined $dist && $dist =~ /\AAlien-(.+)\z/;
                        my $short = $1;
                        next if $short eq 'Base'        || $short eq 'Build';
                        my $matched = ( $short =~ $re ) || ( !$is_glob && defined($abs) && $abs =~ $re );
                        next unless $matched;
                        next if $seen{ lc($short) }++;
                        push @hits,
                            {
                            name        => $short,
                            version     => defined($ver) ? "$ver" : undef,
                            description => $abs,
                            provider    => $self->id,
                            repo        => 'metacpan'
                            };
                    }
                }
            }
        }
        return sort { lc( $a->{name} ) cmp lc( $b->{name} ) } @hits;
    }

    method info ( $spec, %opts ) {
        $spec = Xeno::Spec->parse($spec) unless $spec isa Xeno::Spec;
        my $mod = resolve_alien_module( $spec->name ) // return undef;
        my $inv = $mod;
        my $ver;
        try {
            $ver = $inv->version if $inv->can('version');
        }
        catch ($e) {
            try {
                if ( $mod->can('new') ) {
                    $inv = $mod->new;
                    $ver = $inv->version if $inv->can('version');
                }
            }
            catch ($e2) { };
        }
        $ver = defined($ver) && $ver =~ /\S/ ? trim("$ver") : undef;
        if ( $spec->has_version ) {
            return undef unless defined $ver;
            my $norm = $self->normalize_version($ver) // $ver;
            my $ok   = false;
            try { $ok = $spec->matches_version($norm) } catch ($e) {
                $ok = false;
            };
            return undef unless $ok;
        }
        my $itype      = $inv->can('install_type')                      ? ( $inv->install_type // 'system' ) : 'system';
        my $source     = $itype eq 'share'                              ? 'sandbox'                          : 'system';
        my $prefix     = ( $itype eq 'share' && $inv->can('dist_dir') ) ? $inv->dist_dir                     : undef;
        my $cflags_raw = $opts{static} && $inv->can('cflags_static')    ? $inv->cflags_static                : $inv->cflags;
        my $libs_raw   = $opts{static} && $inv->can('libs_static')      ? $inv->libs_static                  : $inv->libs;
        my ( @inc, @def, @cflags );
        for my $tok ( split_flags( $cflags_raw // '' ) ) {
            if ( $tok =~ /\A-I(.+)\z/ ) {
                push @inc, File::Spec->canonpath($1);
            }
            elsif ( $tok =~ /\A-D(.+)\z/ ) {
                push @def, $1;
            }
            else {
                push @cflags, $tok;
            }
        }
        my ( @ldirs, @libs, @ldflags );
        for my $tok ( split_flags( $libs_raw // '' ) ) {
            if ( $tok =~ /\A-L(.+)\z/ ) {
                push @ldirs, File::Spec->canonpath($1);
            }
            elsif ( $tok =~ /\A-l(.+)\z/ ) {
                push @libs, $1;
            }
            else {
                push @ldflags, $tok;
            }
        }
        my @shared = $inv->can('dynamic_libs')    ? grep { defined && $_ ne '' } $inv->dynamic_libs : ();
        my @bins   = $inv->can('bin_dir')         ? grep { defined && $_ ne '' } $inv->bin_dir      : ();
        my $kind   = ( @libs || @shared || @inc ) ? ( ( @libs || @shared ) ? 'library' : 'header_only' ) : 'binary';
        my $abi    = $opts{abi} // Xeno::ABI->host_abi;
        return Xeno::Receipt->new(
            name         => $spec->name,
            version      => $ver,
            kind         => $kind,
            source       => $source,
            provider     => $self->id,
            abi_key      => $abi->abi_key($kind),
            prefix       => $prefix,
            bin_dirs     => \@bins,
            include_dirs => \@inc,
            defines      => \@def,
            cflags       => \@cflags,
            lib_dirs     => \@ldirs,
            libs         => \@libs,
            ldflags      => \@ldflags,
            shared_libs  => \@shared
        );
    }

    method install ( $spec, %opts ) {
        return $self->info( $spec, %opts ) // die "Alien module for '" . $spec->to_string . "' is not installed or fails version constraint\n";
    }
};
#
1;
