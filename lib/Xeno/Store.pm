use v5.40;
use experimental qw[class builtin];
#
class Xeno::Store v0.0.1 {
    use Digest::SHA qw[sha256_hex];
    use Fcntl          qw[:flock];
    use File::Find     qw[find];
    use File::Path     qw[remove_tree];
    use File::Basename qw[dirname];
    use File::Spec;
    use Xeno::ABI;
    use Xeno::Receipt;
    use Xeno::Util;
    use Xeno::Version;
    #
    field $root_dir : param : reader = undef;
    #
    my sub default_root_dir () {
        return File::Spec->catdir( $ENV{XENO_DATA_HOME}, 'store' ) if defined $ENV{XENO_DATA_HOME} && $ENV{XENO_DATA_HOME} ne '';
        if ( Xeno::Util::is_windows_os($^O) ) {
            my $base = $ENV{LOCALAPPDATA} // $ENV{USERPROFILE};
            return
                defined($base) &&
                $base ne '' ? File::Spec->catdir( $base, 'xeno', 'store' ) : File::Spec->catdir( File::Spec->tmpdir, 'xeno', 'store' );
        }
        my $xdg = $ENV{XDG_DATA_HOME};
        return
            defined($xdg) &&
            $xdg ne '' ? File::Spec->catdir( $xdg, 'xeno', 'store' ) :
            ( defined( $ENV{HOME} ) &&
                $ENV{HOME} ne '' ? File::Spec->catdir( $ENV{HOME}, '.local', 'share', 'xeno', 'store' ) :
                File::Spec->catdir( File::Spec->tmpdir, 'xeno', 'store' ) );
    }
    my sub sanitize_segment ( $val, $label ) {
        die "Store $label must be non-empty\n" unless defined $val && $val =~ /\S/;
        my $s = trim($val);
        die "Unsafe '..' in store $label '$val'\n" if $s =~ /(?:^|[\\\/])\.\.(?:[\\\/]|$)/ || $s eq '..';
        $s                                               =~ s{[\\/]+}{__}g;
        $s                                               =~ s{[:*?"<>|]}{_}g;
        return $s;
    }
    my sub dir_size ($dir) {
        return 0 unless -d $dir;
        my $bytes = 0;
        find(
            {   no_chdir => 1,
                wanted   => sub {
                    $bytes += -s $_ if -f $_ && !-l $_;
                }
            },
            $dir
        );
        return $bytes;
    }

    # Recursively replace concrete prefix paths with '${prefix}' (or vice versa)
    my sub rewrite_paths ( $val, $from_list, $to ) {
        return [ map { __SUB__->( $_, $from_list, $to ) } @$val ]                    if ref($val) eq 'ARRAY';
        return { map { $_ => __SUB__->( $val->{$_}, $from_list, $to ) } keys %$val } if ref($val) eq 'HASH';
        return $val unless defined $val && !ref($val);
        my $out = $val;
        for my $from (@$from_list) {
            next unless defined $from && $from ne '';
            ( my $from_fwd = $from ) =~ s{\\}{/}g;
            $out                     =~ s/\Q$from\E(?=[\\\/]|\z)/$to/g;
            $out                     =~ s/\Q$from_fwd\E(?=[\\\/]|\z)/$to/g if $from_fwd ne $from;
        }
        return $out;
    }
    ADJUST {
        $root_dir = File::Spec->canonpath( $root_dir // default_root_dir() );
    }
    method locks_dir () { File::Spec->catdir( $root_dir, '.locks' ) }
    method roots_dir () { File::Spec->catdir( $root_dir, '.roots' ) }
    method work_root () { File::Spec->catdir( $root_dir, '.work' ) }

    method ensure_layout () {
        Xeno::Util::ensure_dir($root_dir);
        Xeno::Util::ensure_dir( $self->locks_dir );
        Xeno::Util::ensure_dir( $self->roots_dir );
        Xeno::Util::ensure_dir( $self->work_root );
        return $self;
    }

    # Canonical SHA-256 over identity, ABI, resolved options, and dependency Merkle digests
    method compute_digest (%args) {
        my $name        = $args{name}    // die "compute_digest requires 'name'\n";
        my $version     = $args{version} // '';
        my $kind        = lc( $args{kind} // 'library' );
        my $recipe_hash = $args{recipe_hash} // '';
        my $abi         = $args{abi}         // $args{abi_key};
        my $abi_key     = $abi isa Xeno::ABI ? $abi->abi_key($kind) : defined $abi ? $abi : Xeno::ABI->host_abi->abi_key($kind);
        my $options     = $args{options} // {};
        die "compute_digest 'options' must be a HASH ref\n" unless ref($options) eq 'HASH';
        my $raw_deps = $args{dependencies} // [];
        die "compute_digest 'dependencies' must be an ARRAY ref\n" unless ref($raw_deps) eq 'ARRAY';
        my @dep_digests       = sort map { ref($_) eq 'HASH' ? ( $_->{digest} // $_->{id} // '' ) : ( $_ // '' ) } @$raw_deps;
        my $canonical_payload = {
            schema       => 1,
            name         => "$name",
            version      => "$version",
            kind         => $kind,
            recipe_hash  => "$recipe_hash",
            abi_key      => "$abi_key",
            options      => $options,
            dependencies => \@dep_digests
        };
        return sha256_hex( Xeno::Util::encode_json( $canonical_payload, utf8 => true, canonical => true, pretty => false ) );
    }

    method slot_dir (%args) {
        my $name    = sanitize_segment( $args{name},    'name' );
        my $version = sanitize_segment( $args{version}, 'version' );
        my $abi_key = sanitize_segment( $args{abi_key}, 'abi_key' );
        my $digest  = sanitize_segment( $args{digest},  'digest' );
        my $short   = substr( $digest, 0, 8 );
        return File::Spec->catdir( $root_dir, $name, $version, "$abi_key-$short" );
    }

    method receipt_path ($slot) {
        return File::Spec->catfile( $slot, '.xeno', 'receipt.json' );
    }

    method has_slot ($slot) {
        return defined($slot) && -d $slot && -f $self->receipt_path($slot);
    }

    method load_receipt ($slot) {
        my $rfile = $self->receipt_path($slot);
        die "No receipt found at '$rfile'\n" unless -f $rfile;
        my $raw_hash = Xeno::Util::read_json($rfile);
        my $expanded = rewrite_paths( $raw_hash, ['${prefix}'], $slot );
        $expanded->{prefix} = $slot;
        return Xeno::Receipt->from_hash($expanded);
    }

    method write_slot_receipt ( $target_dir, $receipt, @extra_prefixes ) {
        my $hash = $receipt->to_hash;

        # Longest paths first so nested matches don't leave fragments
        my @from        = sort { length($b) <=> length($a) } grep { defined $_ && $_ ne '' } ( $target_dir, $receipt->prefix, @extra_prefixes );
        my $relocatable = rewrite_paths( $hash, \@from, '${prefix}' );
        $relocatable->{prefix} = '${prefix}';
        return Xeno::Util::write_json( $self->receipt_path($target_dir), $relocatable, pretty => true );
    }

    method lock_digest ( $digest, $code ) {
        die "lock_digest requires a CODE ref\n" unless ref($code) eq 'CODE';
        $self->ensure_layout;
        my $safe      = sanitize_segment( $digest, 'digest' );
        my $lock_file = File::Spec->catfile( $self->locks_dir, "$safe.lock" );
        open my $lfh, '>', $lock_file or die "Cannot open lockfile '$lock_file': $!\n";
        flock( $lfh, LOCK_EX ) or die "Cannot lock '$lock_file': $!\n";
        my $ok  = eval { $code->($lfh); 1 };
        my $err = $@;
        flock( $lfh, LOCK_UN );
        close $lfh;
        die $err unless $ok;
        return true;
    }

    method work_dir ($digest) {
        my $safe  = sanitize_segment( $digest, 'digest' );
        my $short = substr( $safe, 0, 12 );
        return File::Spec->catdir( $self->work_root, $short );
    }

    method prepare_work ($digest) {
        $self->ensure_layout;
        my $wroot = $self->work_dir($digest);
        remove_tree($wroot) if -d $wroot;
        my %dirs = (
            root  => $wroot,
            src   => File::Spec->catdir( $wroot, 'src' ),
            bld   => File::Spec->catdir( $wroot, 'bld' ),
            stage => File::Spec->catdir( $wroot, 'stage' )
        );
        Xeno::Util::ensure_dir( $dirs{$_} ) for qw[root src bld stage];
        return \%dirs;
    }

    method promote ( $stage_dir, $receipt ) {
        die "promote() requires a valid stage directory '$stage_dir'\n" unless defined $stage_dir && -d $stage_dir;
        die "promote() requires a Xeno::Receipt instance\n"             unless $receipt isa Xeno::Receipt;
        die "promote() receipt must have a digest\n"                    unless defined $receipt->digest && $receipt->digest ne '';
        my $slot = $self->slot_dir(
            name    => $receipt->name,
            version => $receipt->version // '0.0.0',
            abi_key => $receipt->abi_key // Xeno::ABI->host_abi->abi_key( $receipt->kind ),
            digest  => $receipt->digest
        );
        my $promoted;
        $self->lock_digest(
            $receipt->digest,
            sub {
                if ( $self->has_slot($slot) ) {
                    $promoted = $self->load_receipt($slot);
                    return;
                }
                remove_tree($slot) if -e $slot;
                Xeno::Util::ensure_parent_dir($slot);

                # Write relocatable receipt inside stage_dir before atomic move
                $self->write_slot_receipt( $stage_dir, $receipt, $slot );
                rename $stage_dir, $slot or die "Failed to promote '$stage_dir' to '$slot': $!\n";

                # Clean up leftover .work/<digest12>/{src,bld} if staged inside work_root
                my $wparent = dirname($stage_dir);
                my $wroot   = $self->work_root;
                my $in_work = Xeno::Util::is_windows_os($^O) ? ( lc( File::Spec->canonpath( dirname($wparent) ) ) eq lc($wroot) ) :
                    ( File::Spec->canonpath( dirname($wparent) ) eq $wroot );
                remove_tree($wparent) if $in_work && -d $wparent;
                $promoted = $self->load_receipt($slot);
            }
        );
        return $promoted;
    }

    method list_installed ( $filter_name = undef ) {
        return () unless -d $root_dir;
        my @found;
        opendir( my $dh_root, $root_dir ) or return ();
        my @pkgs = sort grep { !/\A\./ && -d File::Spec->catdir( $root_dir, $_ ) } readdir($dh_root);
        closedir($dh_root);
        for my $pkg_dir (@pkgs) {
            my $pkg_path = File::Spec->catdir( $root_dir, $pkg_dir );
            opendir( my $dh_ver, $pkg_path ) or next;
            my @vers = sort grep { !/\A\./ && -d File::Spec->catdir( $pkg_path, $_ ) } readdir($dh_ver);
            closedir($dh_ver);
            for my $ver_dir (@vers) {
                my $ver_path = File::Spec->catdir( $pkg_path, $ver_dir );
                opendir( my $dh_slot, $ver_path ) or next;
                my @slots = sort grep { !/\A\./ && -d File::Spec->catdir( $ver_path, $_ ) } readdir($dh_slot);
                closedir($dh_slot);
                for my $slot_name (@slots) {
                    my $slot = File::Spec->catdir( $ver_path, $slot_name );
                    next unless $self->has_slot($slot);
                    try {
                        my $r = $self->load_receipt($slot);
                        next if defined $filter_name && $r->name ne $filter_name;
                        push @found, { slot => $slot, receipt => $r };
                    }
                    catch ($e) {
                        next;
                    }
                }
            }
        }
        return @found;
    }

    method find_by_digest ($digest) {
        return undef unless defined $digest && $digest ne '';
        for my $entry ( $self->list_installed ) {
            return $entry->{receipt} if ( $entry->{receipt}->digest // '' ) eq $digest;
        }
        return undef;
    }

    # Root pinning (.roots/) & mark and sweep gc
    method pin_root ( $receipt, %meta ) {
        die "pin_root() requires a Xeno::Receipt with a digest\n"
            unless $receipt isa Xeno::Receipt && defined $receipt->digest && $receipt->digest ne '';
        $self->ensure_layout;
        my $safe = sanitize_segment( $receipt->digest, 'digest' );
        my $path = File::Spec->catfile( $self->roots_dir, "$safe.json" );
        Xeno::Util::write_json(
            $path,
            {   digest  => $receipt->digest,
                name    => $receipt->name,
                version => $receipt->version,
                abi_key => $receipt->abi_key,
                slot    => $receipt->prefix,
                spec    => $meta{spec}
            },
            pretty => true
        );
        return $path;
    }

    method list_roots () {
        my $rdir = $self->roots_dir;
        return () unless -d $rdir;
        opendir( my $dh, $rdir ) or return ();
        my @files = sort grep { /\.json\z/ && -f File::Spec->catfile( $rdir, $_ ) } readdir($dh);
        closedir $dh;
        my @roots;
        for my $f (@files) {
            my $data = eval { Xeno::Util::read_json( File::Spec->catfile( $rdir, $f ) ) };
            push @roots, $data if ref($data) eq 'HASH' && defined $data->{digest};
        }
        return @roots;
    }

    method unpin_root ($target) {
        die "unpin_root() requires a digest, package name, or Xeno::Receipt\n" unless defined $target && $target ne '';
        my $rdir = $self->roots_dir;
        return () unless -d $rdir;
        my $want_digest = $target isa Xeno::Receipt ? $target->digest : undef;
        my @removed;
        for my $rt ( $self->list_roots ) {
            my $match = defined($want_digest) ? ( $rt->{digest} eq $want_digest ) : ( $rt->{digest} eq $target || ( $rt->{name} // '' ) eq $target );
            next unless $match;
            my $safe = sanitize_segment( $rt->{digest}, 'digest' );
            my $path = File::Spec->catfile( $rdir, "$safe.json" );
            unlink $path if -f $path;
            push @removed, $rt;
        }
        return @removed;
    }

    method remove ( $target, %opts ) {
        my @unpinned = $self->unpin_root($target);
        my $gc_res   = $opts{gc} ? $self->gc( dry_run => $opts{dry_run} // false ) : undef;
        return { unpinned => \@unpinned, gc => $gc_res };
    }

    method gc (%opts) {
        my $dry_run     = $opts{dry_run}     // false;
        my $keep_latest = $opts{keep_latest} // false;
        my $extra_roots = $opts{extra_roots} // [];
        my @installed   = $self->list_installed;
        my %by_digest;
        for my $entry (@installed) {
            my $d = $entry->{receipt}->digest // next;
            $by_digest{$d} = $entry;
        }
        my @queue = ( ( map { $_->{digest} } $self->list_roots ), @$extra_roots );
        if ($keep_latest) {
            my %latest_by_key;
            for my $entry (@installed) {
                my $r   = $entry->{receipt};
                my $key = ( $r->name // '' ) . "\0" . ( $r->abi_key // '' );
                my $cur = $latest_by_key{$key};
                if ( !$cur ) {
                    $latest_by_key{$key} = $r;
                }
                else {
                    my $cmp = eval { Xeno::Version::compare( $r->version // '0', $cur->version // '0' ) } // 0;
                    $latest_by_key{$key} = $r if $cmp > 0;
                }
            }
            push @queue, map { $_->digest } grep { defined $_->digest } values %latest_by_key;
        }

        # Mark phase: BFS over transitive dependencies
        my %alive;
        while ( my $dig = shift @queue ) {
            next unless defined $dig && $dig ne '';
            next if $alive{$dig}++;
            if ( my $entry = $by_digest{$dig} ) {
                for my $dep ( $entry->{receipt}->dependencies ) {
                    my $dep_dig = ref($dep) eq 'HASH' ? $dep->{digest} : $dep;
                    push @queue, $dep_dig if defined $dep_dig && !$alive{$dep_dig};
                }
            }
        }

        # Sweep phase
        my ( @kept, @removed, @work_removed );
        my $freed_bytes = 0;
        for my $entry (@installed) {
            my $r = $entry->{receipt};
            my $d = $r->digest // '';
            if ( $d ne '' && $alive{$d} ) {
                push @kept, { digest => $d, name => $r->name, version => $r->version, slot => $entry->{slot} };
                next;
            }
            my $sz = dir_size( $entry->{slot} );
            $freed_bytes += $sz;
            push @removed, { digest => $d, name => $r->name, version => $r->version, slot => $entry->{slot}, bytes => $sz };
            if ( !$dry_run ) {
                remove_tree( $entry->{slot} );

                # Prune empty <version> and <pkg> parent directories cleanly
                my ( undef, $dirs ) = File::Spec->splitpath( $entry->{slot}, 1 );
                my $ver_dir = File::Spec->catdir( ( File::Spec->splitdir($dirs) )[ 0 .. -2 ] );
                rmdir $ver_dir if defined $ver_dir && -d $ver_dir;
                my $pkg_dir = File::Spec->catdir( ( File::Spec->splitdir($dirs) )[ 0 .. -3 ] );
                rmdir $pkg_dir if defined $pkg_dir && -d $pkg_dir;
            }
        }

        # Clean stale .work/* directories
        my $wroot = $self->work_root;
        if ( -d $wroot ) {
            opendir( my $dh, $wroot ) or ();
            if ($dh) {
                my @wdirs = sort grep { !/\A\./ && -d File::Spec->catdir( $wroot, $_ ) } readdir($dh);
                closedir($dh);
                for my $wd (@wdirs) {
                    my $wpath = File::Spec->catdir( $wroot, $wd );
                    my $sz    = dir_size($wpath);
                    $freed_bytes += $sz;
                    push @work_removed, { path => $wpath, bytes => $sz };
                    remove_tree($wpath) unless $dry_run;
                }
            }
        }
        return { dry_run => $dry_run, kept => \@kept, removed => \@removed, work_removed => \@work_removed, freed_bytes => $freed_bytes };
    }
};
#
1;
