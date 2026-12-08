use v5.40;
use Data::Dump;
use experimental 'class';
use utf8;
$|++;

package Xeno v0.0.1 {

    class Xeno { }

    class Xeno::File { }

    class Xeno::Version {
        use overload
            '""'     => sub ( $self, @ ) { $self->raw },
            '<=>'    => sub ( $a, $b, $swap ) { $swap ? compare( $b, $a ) : compare( $a, $b ) },
            'cmp'    => sub ( $a, $b, $swap ) { $swap ? compare( $b, $a ) : compare( $a, $b ) },
            fallback => true;
        #
        field $raw  : param : reader;
        field $core : param : reader = [];
        field $pre  : param : reader = [];
        #
        method is_prerelease () { scalar( $pre->@* ) > 0 }
        #
        my sub cmp_pre_tok ( $a, $b ) {
            my $a_num = $a =~ /\A\d+\z/;
            my $b_num = $b =~ /\A\d+\z/;
            return $a <=> $b if $a_num  && $b_num;
            return -1        if $a_num  && !$b_num;    # SemVer: numeric < alphanumeric
            return 1         if !$a_num && $b_num;
            return $a cmp $b;
        }

        sub parse ( $class, $str ) {
            return $str if $str isa Xeno::Version;
            die "Version must be a non-empty string\n" unless defined $str && $str =~ /\S/;
            my $orig = $str;
            my $s    = trim $str;
            $s =~ s/\A[vV](?=\d)//;                    # strip leading 'v' in v1.2.3
            $s =~ s/\+.*\z//;                          # strip SemVer build metadata
            my ( $core_str, $pre_str ) = split /-/, $s, 2;
            die "Invalid version '$orig'\n" unless defined $core_str && $core_str ne '';
            my @core;

            for my $seg ( split /\./, $core_str, -1 ) {
                if ( $seg =~ /\A(\d+)([A-Za-z]*)\z/ ) {
                    push @core, [ int($1), lc($2) ];
                }
                else {
                    die "Invalid version segment '$seg' in '$orig'\n";
                }
            }
            my @pre;
            if ( defined $pre_str && $pre_str ne '' ) {
                for my $dot_part ( split /\./, $pre_str ) {
                    while ( $dot_part =~ /(\d+|[A-Za-z]+|[^A-Za-z0-9]+)/g ) {
                        my $tok = $1;
                        push @pre, $tok =~ /\A\d+\z/ ? int($tok) : lc($tok);
                    }
                }
            }
            return $class->new( raw => $orig, core => \@core, pre => \@pre );
        }

        sub normalize_distro ( $class, $str ) {
            return undef unless defined $str && $str =~ /\S/;
            my $clean = trim $str;
            $clean =~ s/\A\d+://;                                                                        # epoch (e.g. 1:)
            $clean =~ s/\+(?:dfsg|ds|repack)[^-]*//i;
            $clean =~ s/-(?!(?:alpha|beta|rc|pre|dev)\b)[0-9]+(?:ubuntu|deb|el\d|fc\d|[a-z]*\d)*\z//i;
            return $clean;
        }

        sub compare ( $a, $b ) {
            my $va  = $a isa Xeno::Version ? $a : __PACKAGE__->parse($a);
            my $vb  = $b isa Xeno::Version ? $b : __PACKAGE__->parse($b);
            my @ca  = $va->core;
            my @cb  = $vb->core;
            my $max = @ca > @cb ? @ca : @cb;
            for my $i ( 0 .. $max - 1 ) {
                my $sa  = $ca[$i] // [ 0, '' ];
                my $sb  = $cb[$i] // [ 0, '' ];
                my $cmp = ( $sa->[0] <=> $sb->[0] ) || ( $sa->[1] cmp $sb->[1] );
                return $cmp if $cmp != 0;
            }
            my @pa = $va->prerelease;
            my @pb = $vb->prerelease;
            return 0  if !@pa && !@pb;
            return -1 if @pa  && !@pb;    # prerelease < release
            return 1  if !@pa && @pb;
            my $pmax = @pa > @pb ? @pa : @pb;
            for my $i ( 0 .. $pmax - 1 ) {
                return -1 if $i >= @pa;
                return 1  if $i >= @pb;
                my $cmp = cmp_pre_tok( $pa[$i], $pb[$i] );
                return $cmp if $cmp != 0;
            }
            return 0;
        }
    }

    class Xeno::Version::Constraint {
        use overload
            '""'     => sub ( $self, @ ) { $self->raw },
            fallback => true;
        field $raw      : param : reader;
        field $git_ref  : param : reader = undef;
        field $branches : param : reader = [];
        #
        method is_ref () { defined $git_ref }
        #
        my sub make_core_ver   (@nums) { Xeno::Version->parse( join '.', @nums ); }
        my sub expand_wildcard ( $vstr, $orig ) {
            my @segs = split /\./, $vstr;
            my $wild = pop @segs;
            die "Invalid wildcard '$vstr' in '$orig'\n" if $wild !~ /\A(?:\*|x)\z/i || grep {/\D/} @segs;
            my @low  = map { int($_) } @segs;
            my @high = @low;
            $high[-1]++;
            return ( { op => '>=', ver => make_core_ver( @low, 0 ) }, { op => '<', ver => make_core_ver(@high) } );
        }
        my sub expand_caret ($v) {
            my @nums     = map { $_->[0] } $v->core;
            my $bump_idx = $#nums;
            for my $i ( 0 .. $#nums ) {
                if ( $nums[$i] > 0 ) {
                    $bump_idx = $i;
                    last;
                }
            }
            my @high = @nums[ 0 .. $bump_idx ];
            $high[$bump_idx]++;
            push @high, 0 while @high < 3;
            return ( { op => '>=', ver => $v }, { op => '<', ver => make_core_ver(@high) } );
        }
        my sub expand_tilde ($v) {
            my @nums     = map { $_->[0] } $v->core;
            my $bump_idx = @nums > 2 ? @nums - 2 : @nums - 1;
            my @high     = @nums[ 0 .. $bump_idx ];
            $high[$bump_idx]++;
            push @high, 0 while @high < 3;
            return ( { op => '>=', ver => $v }, { op => '<', ver => make_core_ver(@high) } );
        }
        my sub parse_branch ( $branch_str, $orig ) {
            my @terms;
            my $allow_pre = false;
            my @chunks    = map { trim($_) } split /,/, $branch_str, -1;
            for my $chunk (@chunks) {
                die "Empty ',' clause in version constraint '$orig'\n" if $chunk eq '';
                my $pos = 0;
                my $len = length($chunk);
                while ( $pos < $len ) {
                    if ( substr( $chunk, $pos ) =~ /\A(\s+)/ ) {
                        $pos += length($1);
                        next;
                    }
                    if ( substr( $chunk, $pos ) =~ /\A(latest|\*|x)\b/i ) {
                        push @terms, { op => '*', ver => undef };
                        $pos += length($1);
                        next;
                    }
                    if ( substr( $chunk, $pos ) =~ /\A(!=|>=|<=|=|>|<|\^|~)?\s*([^\s,]+)/ ) {
                        my ( $op, $vstr ) = ( $1 // '', $2 );
                        $pos += $+[0];
                        if ( $op eq '' && $vstr =~ /\A(?:\d+\.)+(?:\*|x)\z/i ) {
                            push @terms, expand_wildcard( $vstr, $orig );
                        }
                        elsif ( $op eq '^' ) {
                            my $v = Xeno::Version->parse($vstr);
                            $allow_pre = true if $v->is_prerelease;
                            push @terms, expand_caret($v);
                        }
                        elsif ( $op eq '~' ) {
                            my $v = Xeno::Version->parse($vstr);
                            $allow_pre = true if $v->is_prerelease;
                            push @terms, expand_tilde($v);
                        }
                        else {
                            my $v = Xeno::Version->parse($vstr);
                            $allow_pre = true if $v->is_prerelease;
                            push @terms, { op => ( $op eq '' ? '=' : $op ), ver => $v };
                        }
                        next;
                    }
                    die "Invalid comparator near '" . substr( $chunk, $pos ) . "' in '$orig'\n";
                }
            }
            return { terms => \@terms, allow_pre => $allow_pre };
        }
        my sub term_matches ( $term, $ver ) {
            my $op = $term->{op};
            return true if $op eq '*';
            my $cmp = Xeno::Version::compare( $ver, $term->{ver} );
            return $cmp == 0 if $op eq '=';
            return $cmp != 0 if $op eq '!=';
            return $cmp > 0  if $op eq '>';
            return $cmp >= 0 if $op eq '>=';
            return $cmp < 0  if $op eq '<';
            return $cmp <= 0 if $op eq '<=';
            die "Unknown op '$op'\n";
        }

        sub parse ( $class, $expr ) {
            die "Version constraint must be a non-empty string\n" unless defined $expr && $expr =~ /\S/;
            my $orig = $expr;
            my $s    = trim($expr);
            if ( $s =~ /\A#(\S+)\z/ ) {
                return $class->new( raw => $orig, git_ref => $1 );
            }
            my @branches;
            for my $branch_str ( split /\s*\|\|\s*/, $s, -1 ) {
                $branch_str = trim($branch_str);
                die "Empty '||' branch in version constraint '$orig'\n" if $branch_str eq '';
                push @branches, parse_branch( $branch_str, $orig );
            }
            return $class->new( raw => $orig, branches => \@branches );
        }

        method satisfies ($candidate) {
            if ( $self->is_ref ) {
                return "$candidate" eq $git_ref || "$candidate" eq "#$git_ref";
            }
            my $ver = $candidate isa Xeno::Version ? $candidate : Xeno::Version->parse($candidate);
            for my $branch ( $branches->@* ) {
                next if $ver->is_prerelease && !$branch->{allow_pre};
                my $ok = true;
                for my $term ( $branch->{terms}->@* ) {
                    if ( !term_matches( $term, $ver ) ) {
                        $ok = false;
                        last;
                    }
                }
                return true if $ok;
            }
            return false;
        }

        method and ($other) {
            my $rhs = $other isa Xeno::Version::Constraint ? $other : __CLASS__->parse($other);
            if ( $self->is_ref || $rhs->is_ref ) {
                die "Cannot intersect incompatible git refs\n" unless $self->is_ref && $rhs->is_ref && $git_ref eq $rhs->git_ref;
                return $self;
            }
            my @merged;
            for my $b1 ( $branches->@* ) {
                for my $b2 ( $rhs->branches ) {
                    push @merged,
                        { terms => [ $b1->{terms}->@*, $b2->{terms}->@* ], allow_pre => ( $b1->{allow_pre} || $b2->{allow_pre} ) ? true : false };
                }
            }
            return __CLASS__->new( raw => "($raw) && (" . $rhs->raw . ')', branches => \@merged );
        }

        method select_best (@candidates) {
            my @parsed = map { $_ isa Xeno::Version ? $_ : Xeno::Version->parse($_) } grep { $self->satisfies($_) } @candidates;
            return undef unless @parsed;
            return ( sort { Xeno::Version::compare( $b, $a ) } @parsed )[0];
        }
    }

    class Xeno::Fetch {
        use Archive::Tar          ();
        use Digest::SHA           ();
        use File::Basename        qw(basename dirname);
        use File::Copy            qw(copy);
        use File::Path            qw(make_path);
        use File::Spec            ();
        use HTTP::Tiny            ();
        use IO::Uncompress::Unzip qw($UnzipError);
        #
        field $download_dir : param : reader = undef;
        field $http_client  : param = undef;
        field $offline      : param = undef;
        field $os           : param = $^O;
        field $git_bin      : param : reader = undef;
        #
        my sub default_download_dir () {
            if ( defined $ENV{EXOTIC_CACHE} && $ENV{EXOTIC_CACHE} ne '' ) {
                return File::Spec->catdir( $ENV{EXOTIC_CACHE}, 'downloads' );
            }
            if ( $^O eq 'MSWin32' ) {
                my $base = $ENV{LOCALAPPDATA} // $ENV{USERPROFILE};
                return
                    defined($base) &&
                    $base ne '' ? File::Spec->catdir( $base, 'exotic', 'cache', 'downloads' ) :
                    File::Spec->catdir( File::Spec->tmpdir, 'exotic', 'downloads' );
            }
            my $xdg = $ENV{XDG_CACHE_HOME};
            return
                defined($xdg) &&
                $xdg ne '' ? File::Spec->catdir( $xdg, 'exotic', 'downloads' ) :
                ( defined( $ENV{HOME} ) &&
                    $ENV{HOME} ne '' ? File::Spec->catdir( $ENV{HOME}, '.cache', 'exotic', 'downloads' ) :
                    File::Spec->catdir( File::Spec->tmpdir, 'exotic', 'downloads' ) );
        }
        my sub find_bin ( $bin, $target_os = $^O ) {
            my $sep  = $target_os eq 'MSWin32' ? ';' : ':';
            my @exts = ('');
            if ( $target_os eq 'MSWin32' && $bin !~ /\.[A-Za-z0-9]+\z/ ) {
                my $pathext = $ENV{PATHEXT} // '.COM;.EXE;.BAT;.CMD';
                @exts = ( '', split /;/, $pathext );
            }
            for my $dir ( split /\Q$sep\E/, ( $ENV{PATH} // '' ) ) {
                next unless defined $dir && $dir ne '';
                for my $ext (@exts) {
                    my $p = File::Spec->catfile( $dir, "$bin$ext" );
                    return $p if -f $p && !-d $p && ( -x $p || ( $target_os eq 'MSWin32' && $ext ne '' ) );
                }
            }
            return undef;
        }
        my sub decode_file_uri ( $uri, $target_os = $^O ) {
            my $p = $uri;
            $p =~ s{\Afile://(?:localhost)?}{}i;
            $p =~ s/%([0-9A-Fa-f]{2})/chr(hex($1))/ge;
            if ( $target_os eq 'MSWin32' && $p =~ m{\A/+([A-Za-z]:.*)\z} ) {
                $p = $1;
            }
            return File::Spec->canonpath($p);
        }
        my sub sanitize_archive_entry ( $raw_path, $strip = 0 ) {
            return undef unless defined $raw_path && $raw_path ne '';
            my $p = $raw_path;
            $p =~ s{\\}{/}g;
            die "Unsafe absolute path in archive: '$raw_path'\n" if $p =~ m{\A/} || $p =~ m{\A[A-Za-z]:};
            my @parts = grep { $_ ne '' && $_ ne '.' } split m{/}, $p;
            for my $seg (@parts) {
                die "Unsafe path traversal '..' in archive: '$raw_path'\n" if $seg eq '..';
            }
            return undef if @parts <= $strip;
            splice @parts, 0, $strip if $strip > 0;
            return File::Spec->catfile(@parts);
        }
        my sub detect_format ($archive) {
            my $lc = lc($archive);
            return 'tar.gz'  if $lc =~ /\.(?:tar\.gz|tgz)\z/;
            return 'tar.bz2' if $lc =~ /\.(?:tar\.bz2|tbz2?)\z/;
            return 'tar.xz'  if $lc =~ /\.(?:tar\.xz|txz)\z/;
            return 'tar'     if $lc =~ /\.tar\z/;
            return 'zip'     if $lc =~ /\.zip\z/;
            return '7z'      if $lc =~ /\.7z\z/;
            die "Cannot determine archive format for '$archive'\n";
        }
        ADJUST {
            $download_dir = File::Spec->canonpath( $download_dir // default_download_dir() );
            $offline //= ( $ENV{EXOTIC_OFFLINE} ? true : false );
            $git_bin //= find_bin( 'git', $os );
        }

        method sha256_file ($file) {
            die "File '$file' does not exist\n" unless defined $file && -f $file;
            return Digest::SHA->new(256)->addfile( $file, 'b' )->hexdigest;
        }

        method verify_sha256 ( $file, $expected ) {
            die "Expected SHA-256 digest must be non-empty\n" unless defined $expected && $expected =~ /\S/;
            my $want   = lc( trim($expected) );
            my $actual = lc( $self->sha256_file($file) );
            if ( $actual ne $want ) {
                die "SHA-256 mismatch for '$file': expected $want, got $actual\n";
            }
            return true;
        }

        method _download_via_os_tool ( $url, $tmp_dest ) {
            if ( my $curl = find_bin( 'curl', $os ) ) {
                return system( $curl, '-fsSL', '-o', $tmp_dest, $url ) == 0;
            }
            if ( my $wget = find_bin( 'wget', $os ) ) {
                return system( $wget, '-q', '-O', $tmp_dest, $url ) == 0;
            }
            if ( my $fetch = find_bin( 'fetch', $os ) ) {
                return system( $fetch, '-q', '-o', $tmp_dest, $url ) == 0;
            }
            if ( $os eq 'MSWin32' ) {
                if ( my $ps = find_bin( 'powershell', $os ) ) {
                    ( my $u_esc = $url )      =~ s/'/''/g;
                    ( my $d_esc = $tmp_dest ) =~ s/'/''/g;
                    return system( $ps, '-NoProfile', '-Command', "Invoke-WebRequest -UseBasicParsing -Uri '$u_esc' -OutFile '$d_esc'" ) == 0;
                }
            }
            return false;
        }

        method download ( $url, $dest, %opts ) {
            die "URL must be non-empty\n"  unless defined $url  && $url  =~ /\S/;
            die "Dest must be non-empty\n" unless defined $dest && $dest =~ /\S/;
            if ( defined $opts{sha256} && -f $dest ) {
                my $ok = false;
                try { $ok = $self->verify_sha256( $dest, $opts{sha256} ) } catch ($e) {
                    $ok = false
                }
                return $dest if $ok;
            }
            my $parent = dirname($dest);
            make_path($parent) unless -d $parent;
            my $tmp = "$dest.tmp.$$";
            try {
                if ( $url =~ m{\Afile://}i || -f $url ) {
                    my $src = $url =~ m{\Afile://}i ? decode_file_uri( $url, $os ) : $url;
                    die "Local source '$src' does not exist\n" unless -f $src;
                    copy( $src, $tmp ) or die "Failed to copy '$src' to '$tmp': $!\n";
                }
                else {
                    die "Cannot download '$url' in offline mode\n" if $offline && !defined($http_client);
                    my $client = $http_client // HTTP::Tiny->new( verify_SSL => 1, timeout => 30 );
                    my $res    = $client->mirror( $url, $tmp );
                    if ( !$res->{success} ) {

                        # Fall back to OS downloader if HTTP::Tiny lacks IO::Socket::SSL
                        my $is_ssl_gap = ( $res->{status} // 0 ) == 599 && ( $res->{content} // '' ) =~ /IO::Socket::SSL|SSL/i;
                        if ( !defined($http_client) && $is_ssl_gap && $self->_download_via_os_tool( $url, $tmp ) ) {

                            # Fallback succeeded
                        }
                        else {
                            die "Failed to download '$url': HTTP $res->{status} " . ( $res->{reason} // '' ) . "\n";
                        }
                    }
                }
                $self->verify_sha256( $tmp, $opts{sha256} ) if defined $opts{sha256};
                rename $tmp, $dest or die "Failed to finalize download '$dest': $!\n";
            }
            catch ($err) {
                unlink $tmp if -f $tmp;
                die $err;
            }
            return $dest;
        }

        method fetch ( $url, %opts ) {
            my $fname = $opts{filename};
            if ( !defined $fname ) {
                ( my $clean = $url ) =~ s/[?#].*\z//;
                $fname = basename($clean);
                $fname = 'archive.bin' unless defined $fname && $fname =~ /\S/;
            }
            my $prefix = defined $opts{sha256} ? substr( lc( trim( $opts{sha256} ) ), 0, 12 ) . '-' : '';
            my $dest   = File::Spec->catfile( $download_dir, "$prefix$fname" );
            return $self->download( $url, $dest, %opts );
        }

        method is_git_url ($url) {
            return false unless defined $url && $url =~ /\S/;
            return true if $url =~ m{\Agit(?:\+[a-z0-9_-]+)?://}i;
            return true if $url =~ m{\Agit@[^:]+:.+\.git\z}i;
            return true if $url =~ m{\.git\z}i;
            return false;
        }

        method run_git ( $dir, @args ) {
            my $bin = $git_bin // die "git binary not found on PATH\n";
            my @cmd = ( defined $dir ? ( $bin, '-C', $dir, @args ) : ( $bin, @args ) );
            my $rc  = system(@cmd);
            die "git command failed (exit " . ( $rc >> 8 ) . "): @cmd\n" unless $rc == 0;
            return true;
        }

        method capture_git ( $dir, @args ) {
            my $bin = $git_bin // return ( '', -1 );
            my @cmd = ( defined $dir ? ( $bin, '-C', $dir, @args ) : ( $bin, @args ) );
            open my $old_err, '>&', \*STDERR;
            open STDERR,      '>',  File::Spec->devnull;
            my $ok = open my $fh, '-|', @cmd;
            open STDERR, '>&', $old_err if $old_err;
            return ( '', -1 ) unless $ok;
            local $/;
            my $out = <$fh> // '';
            close $fh;
            return ( trim($out), $? >> 8 );
        }

        method git_head_commit ($dir) {
            my ( $out, $rc ) = $self->capture_git( $dir, 'rev-parse', 'HEAD' );
            return $rc == 0 && $out =~ /\A[0-9a-f]{40}\z/i ? $out : undef;
        }

        method checkout_git ( $url, $dest_dir, %opts ) {
            die "Git URL must be non-empty\n"               unless defined $url      && $url      =~ /\S/;
            die "Destination directory must be non-empty\n" unless defined $dest_dir && $dest_dir =~ /\S/;
            my $is_local = ( $url =~ m{\Afile://}i || -d $url );
            die "Cannot clone remote git repository '$url' in offline mode\n" if $offline && !$is_local;
            my $clean_url = $url;
            $clean_url =~ s{\Agit\+([a-z0-9_-]+://.+)}{$1}i;

            # Keep file:// URIs (or convert local directories to file://) so git honors --depth on local repos
            if ( $clean_url !~ m{://} && -d $clean_url ) {
                ( my $p = File::Spec->rel2abs($clean_url) ) =~ s{\\}{/}g;
                $clean_url = $p =~ m{\A/} ? "file://$p" : "file:///$p";
            }
            my $ref        = $opts{ref}        // $opts{commit} // $opts{tag} // $opts{branch};
            my $depth      = $opts{depth}      // 1;
            my $submodules = $opts{submodules} // true;
            make_path($dest_dir) unless -d $dest_dir;
            my @base_clone = ( $git_bin, '-c', 'advice.detachedHead=false', 'clone', '--quiet', '--depth', $depth );
            my $cloned     = false;
            if ( defined $ref && $ref ne '' ) {

                # Try shallow clone targeting branch/tag directly
                my @clone = ( @base_clone, '--branch', $ref, $clean_url, $dest_dir );
                $cloned = ( system(@clone) == 0 );
                if ( !$cloned ) {

                    # Fall back to init + fetch for commit SHAs
                    $self->run_git( $dest_dir, 'init',   '--quiet' );
                    $self->run_git( $dest_dir, 'remote', 'add',     'origin',  $clean_url );
                    $self->run_git( $dest_dir, 'fetch',  '--quiet', '--depth', $depth, 'origin', $ref );
                    $self->run_git( $dest_dir, '-c',     'advice.detachedHead=false', 'checkout', '--quiet', 'FETCH_HEAD' );
                    $cloned = true;
                }
            }
            else {
                $self->run_git( undef, '-c', 'advice.detachedHead=false', 'clone', '--quiet', '--depth', $depth, $clean_url, $dest_dir );
                $cloned = true;
            }
            if ( $submodules && -f File::Spec->catfile( $dest_dir, '.gitmodules' ) ) {
                $self->run_git( $dest_dir, 'submodule', 'update', '--init', '--recursive', '--depth', $depth );
            }
            return $self->git_head_commit($dest_dir);
        }

        method _extract_tar ( $archive, $dest_dir, $strip ) {
            my $tar = Archive::Tar->new;
            $tar->read($archive) or die "Failed to read tar archive '$archive': " . ( $tar->error // 'unknown error' ) . "\n";
            my @extracted;
            for my $entry ( $tar->get_files ) {
                my $rel = sanitize_archive_entry( $entry->full_path, $strip );
                next unless defined $rel;
                my $out = File::Spec->catfile( $dest_dir, $rel );
                if ( $entry->is_dir ) {
                    make_path($out) unless -d $out;
                }
                elsif ( $entry->is_symlink ) {
                    my $target = $entry->linkname;
                    die "Unsafe symlink target '$target' in '$archive'\n"
                        if $target =~ m{\A/} || $target =~ m{\A[A-Za-z]:} || $target =~ m{(?:\A|[/\\])\.\.(?:[/\\]|\z)};
                    my $pdir = dirname($out);
                    make_path($pdir) unless -d $pdir;
                    if ( $os ne 'MSWin32' ) {
                        unlink $out if -l $out || -e $out;
                        symlink $target, $out or die "Failed to create symlink '$out': $!\n";
                    }
                    push @extracted, $rel;
                }
                elsif ( $entry->is_file ) {
                    my $pdir = dirname($out);
                    make_path($pdir) unless -d $pdir;
                    open my $fh, '>:raw', $out or die "Cannot write '$out': $!\n";
                    print {$fh} $entry->get_content;
                    close $fh;
                    if ( $os ne 'MSWin32' && defined $entry->mode ) {
                        chmod( $entry->mode & 0777, $out );
                    }
                    push @extracted, $rel;
                }
            }
            return @extracted;
        }

        method _extract_zip ( $archive, $dest_dir, $strip ) {
            my $u = IO::Uncompress::Unzip->new($archive) or die "Failed to open zip archive '$archive': $UnzipError\n";
            my @extracted;
            my $status = 1;
            while ( $status > 0 ) {
                my $hdr      = $u->getHeaderInfo() // last;
                my $raw_name = $hdr->{Name};
                my $is_dir   = defined($raw_name) && $raw_name =~ m{[\\/]\z};
                my $rel      = sanitize_archive_entry( $raw_name, $strip );
                if ( defined $rel ) {
                    my $out = File::Spec->catfile( $dest_dir, $rel );
                    if ($is_dir) {
                        make_path($out) unless -d $out;
                    }
                    else {
                        my $pdir = dirname($out);
                        make_path($pdir) unless -d $pdir;
                        open my $fh, '>:raw', $out or die "Cannot write '$out': $!\n";
                        my $buf;
                        while (1) {
                            my $n = $u->read( $buf, 65536 );
                            die "Zip read error in '$archive': $UnzipError\n" if !defined($n) || $n < 0;
                            last                                              if $n == 0;
                            print {$fh} $buf;
                        }
                        close $fh;
                        push @extracted, $rel;
                    }
                }
                $status = $u->nextStream();
                die "Zip stream error in '$archive': $UnzipError\n" if $status < 0;
            }
            return @extracted;
        }

        method _extract_external ( $archive, $dest_dir, $format, $strip ) {
            if ( $format eq 'tar.xz' ) {
                my $tar = find_bin( 'tar', $os ) // die "Cannot extract '$archive': external 'tar' not found\n";
                my @cmd = ( $tar, '-xf', $archive, '-C', $dest_dir );
                push @cmd, "--strip-components=$strip" if $strip > 0;
                system(@cmd) == 0 or die "tar failed extracting '$archive'\n";
                return ();
            }
            if ( $format eq '7z' ) {
                my $sevenz = find_bin( '7z', $os ) // find_bin( '7za', $os ) // die "Cannot extract '$archive': external '7z' not found\n";
                die "strip_components is not supported for .7z fallback yet\n" if $strip > 0;
                system( $sevenz, 'x', '-y', "-o$dest_dir", $archive ) == 0 or die "7z failed extracting '$archive'\n";
                return ();
            }
            die "Unsupported archive format '$format'\n";
        }

        method extract ( $archive, $dest_dir, %opts ) {
            die "Archive '$archive' does not exist\n"       unless defined $archive  && -f $archive;
            die "Destination directory must be non-empty\n" unless defined $dest_dir && $dest_dir =~ /\S/;
            my $strip  = $opts{strip_components} // 0;
            my $format = $opts{format}           // detect_format($archive);
            make_path($dest_dir) unless -d $dest_dir;
            if ( $format eq 'tar' || $format eq 'tar.gz' || $format eq 'tar.bz2' ) {
                return $self->_extract_tar( $archive, $dest_dir, $strip );
            }
            if ( $format eq 'zip' ) {
                return $self->_extract_zip( $archive, $dest_dir, $strip );
            }
            return $self->_extract_external( $archive, $dest_dir, $format, $strip );
        }

        method fetch_and_extract ( $url, $dest_dir, %opts ) {
            my $archive = $self->fetch( $url, sha256 => $opts{sha256}, filename => $opts{filename} );
            return $self->extract( $archive, $dest_dir, strip_components => $opts{strip_components} // 0, format => $opts{format} );
        }
    }

    class Xeno::Language {
        method check_main($source) {...}
        method load()              {...}
        method xeno ()             {...}
    }

    class Xeno::Language::ascendc : isa(Xeno::Language) { }

    class Xeno::Language::asm : isa(Xeno::Language) { }

    class Xeno::Language::cpp : isa(Xeno::Language) { }

    class Xeno::Language::c : isa(Xeno::Language) { }

    class Xeno::Language::csharp : isa(Xeno::Language) { }

    class Xeno::Language::cuda : isa(Xeno::Language) { }

    class Xeno::Language::dlang : isa(Xeno::Language) { }

    class Xeno::Language::fortran : isa(Xeno::Language) { }

    class Xeno::Language::golang : isa(Xeno::Language) { }

    class Xeno::Language::kotlin : isa(Xeno::Language) { }

    class Xeno::Language::msrc : isa(Xeno::Language) { }

    class Xeno::Language::nim : isa(Xeno::Language) { }

    class Xeno::Language::objcpp : isa(Xeno::Language) { }

    class Xeno::Language::pascal : isa(Xeno::Language) { }

    class Xeno::Language::perl : isa(Xeno::Language) { }

    class Xeno::Language::rust : isa(Xeno::Language) { }

    class Xeno::Language::swift : isa(Xeno::Language) { }

    class Xeno::Language::zig : isa(Xeno::Language) { }
    #
    class Xeno::UX {
        field $is_windows = ( $^O eq 'MSWin32' );
        field $orig_mode_in;
        field $orig_mode_out;
        field $orig_cp;
        field $h_in;
        field $h_out;
        field $termios;
        field $orig_lflag;
        field $raw_active    = false;
        field $in_alt_screen = false;

        # Accessibility
        field $no_color       : reader : param = ( exists $ENV{NO_COLOR} && length( $ENV{NO_COLOR} ) > 0 ) || ( ( $ENV{TERM} // '' ) eq 'dumb' );
        field $ascii_mode     : reader : param = ( $ENV{LANG} // '' ) !~ /utf-?8/i && ( $ENV{LC_ALL} // '' ) !~ /utf-?8/i && !$is_windows;
        field $spinner_frames : reader : param
            = $ascii_mode ? [ '[ - ]', '[ \\ ]', '[ | ]', '[ / ]' ] : [ '⠋', '⠙', '⠹', '⠸', '⠼', '⠴', '⠦', '⠧', '⠇', '⠏' ];

        # Task Monitor State
        field $tasks                 = [];
        field $task_logs             = [];
        field $task_max_logs : param = 4;
        field $task_spinner_idx      = 0;
        field $task_rendered_lines   = 0;
        #
        ADJUST {    # Windows UTF-8 code page setup (this persists for the entire process so...!)

            # Crash protection...
            $SIG{INT}     = sub { $self->cleanup_process(); exit 130; };
            $SIG{TERM}    = sub { $self->cleanup_process(); exit 143; };
            $SIG{HUP}     = sub { $self->cleanup_process(); exit 129; };
            $SIG{__DIE__} = sub ($err) { $self->cleanup_process(); warn $err; exit 1; };
            #
            binmode STDOUT, ':encoding(UTF-8)';
            binmode STDERR, ':encoding(UTF-8)';
            binmode STDIN;
            #
            return unless $is_windows;
            state $done = 0;
            return if $done;
            $done = 1;
            require Win32::API;
            my $GetConsoleOutputCP = Win32::API->new( 'kernel32', 'UINT GetConsoleOutputCP()' );
            my $SetConsoleOutputCP = Win32::API->new( 'kernel32', 'BOOL SetConsoleOutputCP(UINT wCodePageID)' );
            my $SetConsoleCP       = Win32::API->new( 'kernel32', 'BOOL SetConsoleCP(UINT wCodePageID)' );
            $orig_cp = $GetConsoleOutputCP->Call();
            $SetConsoleOutputCP->Call(65001);
            $SetConsoleCP->Call(65001);
        }
        method DESTROY { $self->cleanup_process }
        #
        method bold($s)    { $no_color ? $s : "\e[1m$s\e[0m" }
        method dim($s)     { $no_color ? $s : "\e[2m$s\e[0m" }
        method rev($s)     {"\e[7m$s\e[0m"}
        method red($s)     { $no_color ? $s : "\e[31m$s\e[0m" }
        method green($s)   { $no_color ? $s : "\e[32m$s\e[0m" }
        method yellow($s)  { $no_color ? $s : "\e[33m$s\e[0m" }
        method magenta($s) { $no_color ? $s : "\e[35m$s\e[0m" }
        method cyan($s)    { $no_color ? $s : "\e[36m$s\e[0m" }
        method gray($s)    { $no_color ? $s : "\e[90m$s\e[0m" }
        #
        method is_interactive() { ( -t STDIN && -t STDOUT && !$self->is_ci() ) }
        method is_ci()          { ( exists $ENV{CI} || exists $ENV{CONTINUOUS_INTEGRATION} ) }

        method get_size() {
            my ( $rows, $cols ) = !$is_windows && qx[stty size 2>/dev/null] =~ /^(\d+)\s+(\d+)$/ ? ( $1, $2 ) : ( 24, 80 );
            $rows = $ENV{LINES}   if defined $ENV{LINES}   && $ENV{LINES}   =~ /^\d+$/;
            $cols = $ENV{COLUMNS} if defined $ENV{COLUMNS} && $ENV{COLUMNS} =~ /^\d+$/;
            return ( $rows, $cols );
        }
        method show_cursor() { print "\e[?25h" if $self->is_interactive; }
        method hide_cursor() { print "\e[?25l" if $self->is_interactive; }

        method enter_alt_screen() {
            return if $in_alt_screen || !$self->is_interactive;
            print "\e[?1049h\e[H";
            $in_alt_screen = 1;
        }

        method leave_alt_screen() {
            return if !$in_alt_screen;
            print "\e[?1049l";
            $in_alt_screen = 0;
        }

        method enable_raw() {
            return if $raw_active || !$self->is_interactive;
            if ($is_windows) {
                require Win32::API;
                my $GetStdHandle   = Win32::API->new( 'kernel32', 'HANDLE GetStdHandle(DWORD nStdHandle)' );
                my $GetConsoleMode = Win32::API->new( 'kernel32', 'BOOL GetConsoleMode(HANDLE hConsoleHandle, LPDWORD lpMode)' );
                my $SetConsoleMode = Win32::API->new( 'kernel32', 'BOOL SetConsoleMode(HANDLE hConsoleHandle, DWORD dwMode)' );
                $h_in  = $GetStdHandle->Call(-10);
                $h_out = $GetStdHandle->Call(-11);
                my $buf_in  = pack 'L', 0;
                my $buf_out = pack 'L', 0;
                $GetConsoleMode->Call( $h_in,  $buf_in );
                $GetConsoleMode->Call( $h_out, $buf_out );
                $orig_mode_in  = unpack 'L', $buf_in;
                $orig_mode_out = unpack 'L', $buf_out;
                my $raw_in  = ( $orig_mode_in & ~( 0x0002 | 0x0004 ) ) | 0x0200;
                my $raw_out = $orig_mode_out | 0x0004;
                $SetConsoleMode->Call( $h_in,  $raw_in );
                $SetConsoleMode->Call( $h_out, $raw_out );
            }
            else {
                require POSIX;
                $termios = POSIX::Termios->new;
                $termios->getattr( fileno STDIN );
                $orig_lflag = $termios->getlflag;
                $termios->setlflag( $orig_lflag & ~( POSIX::ECHO() | POSIX::ICANON() ) );
                $termios->setattr( fileno STDIN, POSIX::TCSANOW() );
            }
            $self->hide_cursor();
            $raw_active = 1;
        }

        method restore() {
            $self->leave_alt_screen();
            $self->show_cursor();
            if ($is_windows) {
                require Win32::API;
                if ( defined $orig_mode_in ) {
                    my $SetConsoleMode = Win32::API->new( 'kernel32', 'BOOL SetConsoleMode(HANDLE hConsoleHandle, DWORD dwMode)' );
                    $SetConsoleMode->Call( $h_in,  $orig_mode_in );
                    $SetConsoleMode->Call( $h_out, $orig_mode_out );
                }
            }
            elsif ( defined $termios && $raw_active ) {
                $termios->setlflag($orig_lflag);
                $termios->setattr( fileno(STDIN), POSIX::TCSANOW() );
            }
            $raw_active = 0;
        }

        method cleanup_process() {
            $self->restore();
            if ( $is_windows && defined $orig_cp ) {
                require Win32::API;
                my $SetConsoleOutputCP = Win32::API->new( 'kernel32', 'BOOL SetConsoleOutputCP(UINT wCodePageID)' );
                my $SetConsoleCP       = Win32::API->new( 'kernel32', 'BOOL SetConsoleCP(UINT wCodePageID)' );
                $SetConsoleOutputCP->Call($orig_cp);
                $SetConsoleCP->Call($orig_cp);
            }
        }

        method read_key( $timeout = undef ) {
            my $rin = '';
            vec( $rin, fileno STDIN, 1 ) = 1;
            if ( defined $timeout ) {
                my $found = select( my $rout = $rin, undef, undef, $timeout );
                return undef unless $found;
            }
            sysread STDIN, my ($char), 1;
            return undef unless defined $char && length($char);
            if ( $char eq "\e" ) {
                my $rin2 = '';
                vec( $rin2, fileno STDIN, 1 ) = 1;
                if ( select( my $rout2 = $rin2, undef, undef, 0.04 ) ) {
                    sysread STDIN, my ($c2), 1;
                    if ( $c2 eq '[' ) {
                        sysread STDIN, my ($c3), 1;
                        return 'UP'    if $c3 eq 'A';
                        return 'DOWN'  if $c3 eq 'B';
                        return 'RIGHT' if $c3 eq 'C';
                        return 'LEFT'  if $c3 eq 'D';
                    }
                }
                return 'ESC';
            }
            return 'ENTER'     if $char eq "\n"   || $char eq "\r";
            return 'BACKSPACE' if $char eq "\x7f" || $char eq "\x08";
            return 'TAB'       if $char eq "\t";
            return 'SPACE'     if $char eq ' ';
            return 'CTRL_C'    if $char eq "\x03";
            my $byte  = ord $char;
            my $extra = 0;
            if    ( ( $byte & 0xE0 ) == 0xC0 ) { $extra = 1; }
            elsif ( ( $byte & 0xF0 ) == 0xE0 ) { $extra = 2; }
            elsif ( ( $byte & 0xF8 ) == 0xF0 ) { $extra = 3; }

            if ( $extra > 0 ) {
                sysread STDIN, my ($tail), $extra;
                my $seq = $char . $tail;
                utf8::decode($seq);
                return $seq;
            }
            return $char;
        }

        method sym($name) {
            state $palette = {
                branch_item => $ascii_mode ? '|-- ' : '├── ',
                branch_last => $ascii_mode ? '\-- ' : '└── ',
                branch_vert => $ascii_mode ? '|   ' : '│   ',
                branch_none => '    ',
                node_open   => $ascii_mode ? '[-] '  : '▾ ',
                node_close  => $ascii_mode ? '[+] '  : '▸ ',
                node_leaf   => $ascii_mode ? ' *  '  : ' • ',
                pass_icon   => $ascii_mode ? '[OK]'  : '✔',
                fail_icon   => $ascii_mode ? '[ERR]' : '✖',
                wait_icon   => $ascii_mode ? '[-]'   : '•',
                rule_char   => $ascii_mode ? '-'     : '─',
                scroll_up   => $ascii_mode ? '^'     : '▲',
                scroll_down => $ascii_mode ? 'v'     : '▼'
            };
            return $palette->{$name} // '?';
        }

        method ask_bool( $prompt, $default = true ) {
            return $default unless $self->is_interactive();
            $self->enable_raw();
            $self->hide_cursor();
            my $hint = $default ? '[Y/n]' : '[y/N]';
            printf '%s %s ', $prompt, $self->gray($hint);
            while (1) {
                my $k = $self->read_key();
                exit 1 if $k eq 'CTRL_C';
                if ( $k eq 'ENTER' ) {
                    print $default ? "yes\n" : "no\n";
                    return $default;
                }
                elsif ( lc $k eq 'y' ) {
                    print "yes\n";
                    return true;
                }
                elsif ( lc $k eq 'n' ) {
                    print "no\n";
                    return false;
                }
            }
        }

        method ask_string( $prompt, $default = '' ) {
            return $default unless $self->is_interactive();
            $self->enable_raw();
            $self->show_cursor();
            my $buffer     = '';
            my $cursor_pos = 0;
            my $render     = sub {
                print "\r\e[2K" . $self->bold($prompt) . ': ';
                if ( length($buffer) == 0 && length($default) > 0 ) {
                    print $self->gray($default) . "\e[" . length($default) . 'D';
                }
                else {
                    print $buffer;
                    my $shift = length($buffer) - $cursor_pos;
                    print "\e[${shift}D" if $shift > 0;
                }
            };
            $render->();
            while (1) {
                my $k = $self->read_key();
                exit 1 if $k eq 'CTRL_C';
                if ( $k eq 'ENTER' ) {
                    $self->hide_cursor();
                    my $res = length($buffer) ? $buffer : $default;
                    print "\r\e[2K" . $self->bold($prompt) . ': ' . $self->green($res) . "\n";
                    return $res;
                }
                elsif ( $k eq 'LEFT' ) {
                    $cursor_pos-- if $cursor_pos > 0;
                }
                elsif ( $k eq 'RIGHT' ) {
                    $cursor_pos++ if $cursor_pos < length($buffer);
                }
                elsif ( $k eq 'BACKSPACE' ) {
                    if ( $cursor_pos > 0 ) {
                        substr $buffer, $cursor_pos - 1, 1, '';
                        $cursor_pos--;
                    }
                }
                elsif ( length($k) == 1 && ord($k) >= 32 ) {
                    substr $buffer, $cursor_pos, 0, $k;
                    $cursor_pos++;
                }
                $render->();
            }
        }

        method select( $title, @options ) {
            return $options[0] unless $self->is_interactive();
            $self->enable_raw();
            $self->hide_cursor();
            my $selected = 0;
            my $lines    = scalar @options;
            print $self->bold($title) . "\n" . ( "\n" x $lines );
            while (1) {
                print "\e[${lines}A";
                for my $i ( 0 .. $#options ) {
                    print "\r\e[2K";
                    my $opt_str = sprintf '  %-30s', $options[$i];
                    say $i == $selected ? $self->cyan('>') . ' ' . $self->rev($opt_str) : '  ' . $self->gray( $options[$i] );
                }
                my $k = $self->read_key();
                exit 1 if $k eq 'CTRL_C';
                if ( $k eq 'UP' ) {
                    $selected = ( $selected - 1 ) % @options;
                }
                elsif ( $k eq 'DOWN' ) {
                    $selected = ( $selected + 1 ) % @options;
                }
                elsif ( $k eq 'ENTER' ) {
                    return $options[$selected];
                }
            }
        }

        method toggle_tree( $title, $input_items ) {

            # Normalize input (Determine format once at root level)
            my $is_nested_input = grep { exists $_->{children} } @$input_items;
            my sub process_nested ( $items, $parent_id = undef ) {
                my @res;
                for my $it (@$items) {
                    my $node = {%$it};

                    # Crucial: assign parent_id to leaf nodes as well!
                    $node->{depends_on} //= $parent_id if defined $parent_id;
                    $node->{children} = $it->{children} && ref( $it->{children} ) eq 'ARRAY' ? [ __SUB__->( $it->{children}, $node->{id} ) ] : [];
                    push @res, $node;
                }
                return @res;
            }
            my sub process_flat ($items) {
                my %nodes = map { $_->{id} => { %$_, children => [] } } @$items;
                my @roots;
                for my $it (@$items) {
                    my $id = $it->{id};
                    if ( my $pid = $it->{depends_on} ) {
                        if ( $nodes{$pid} ) {
                            push @{ $nodes{$pid}{children} }, $nodes{$id};
                        }
                        else {
                            push @roots, $nodes{$id};
                        }
                    }
                    else {
                        push @roots, $nodes{$id};
                    }
                }
                return @roots;
            }
            my @tree = $is_nested_input ? process_nested($input_items) : process_flat($input_items);

            # Flatten tree into display order with connected branch lines
            my sub flatten_tree ( $node, $prefix = '', $is_last = 1, $is_root = 1 ) {
                my @flat;
                my $branch       = '';
                my $child_prefix = $prefix;
                if ( !$is_root ) {
                    $branch = $is_last ? $self->sym('branch_last') : $self->sym('branch_item');
                    $child_prefix .= $is_last ? $self->sym('branch_none') : $self->sym('branch_vert');
                }
                push @flat, { node => $node, prefix => $prefix . $branch };
                my $children = $node->{children} // [];
                for my $i ( 0 .. $#$children ) {
                    my $last = ( $i == $#$children );
                    push @flat, __SUB__->( $children->[$i], $child_prefix, $last, 0 );
                }
                return @flat;
            }
            my @entries    = map { flatten_tree( $tree[$_], '', ( $_ == $#tree ), 1 ) } 0 .. $#tree;
            my @flat_nodes = map { $_->{node} } @entries;
            my %node_map   = map { $_->{id} => $_ } @flat_nodes;
            #
            my $is_active;
            $is_active = sub ($node) {
                return 0 unless $node->{val};
                if ( my $pid = $node->{depends_on} ) {
                    my $parent = $node_map{$pid};
                    return 0 if !$parent || !$is_active->($parent);
                }
                return 1;
            };
            my sub is_disabled ($node) {
                if ( my $pid = $node->{depends_on} ) {
                    my $parent = $node_map{$pid};
                    return 1 if !$parent || !$is_active->($parent);
                }
                return 0;
            }
            return { map { $_->{id} => $is_active->($_) } @flat_nodes } unless $self->is_interactive();
            #
            $self->enable_raw();
            $self->hide_cursor();
            my $selected = 0;
            my $lines    = scalar @entries;
            print $self->bold($title) . ' ' . $self->gray('(SPACE toggles, ENTER confirms)') . ( "\n" x ( $lines + 1 ) );

            # Ensure initial cursor starts on the first ENABLED item
            if ( is_disabled( $entries[$selected]{node} ) ) {
                for my $i ( 0 .. $#entries ) {
                    if ( !is_disabled( $entries[$i]{node} ) ) {
                        $selected = $i;
                        last;
                    }
                }
            }
            while (1) {
                print "\e[${lines}A";
                for my $i ( 0 .. $#entries ) {
                    my $entry    = $entries[$i];
                    my $node     = $entry->{node};
                    my $disabled = is_disabled($node);
                    my $box      = $node->{val}        ? $self->green('[x]') : '[ ]';
                    my $pointer  = ( $i == $selected ) ? $self->cyan('>')    : ' ';
                    print "\r\e[2K$pointer ";
                    if ($disabled) {
                        say $entry->{prefix} . $self->gray("[-] $node->{label} (requires $node->{depends_on})");
                    }
                    else {
                        my $lbl = ( $i == $selected ) ? $self->bold( $node->{label} ) : $node->{label};
                        say "$entry->{prefix}$box $lbl";
                    }
                }
                my $k = $self->read_key();
                exit 1 if $k eq 'CTRL_C';

                # Navigation: Skips disabled leaves at any depth level
                if ( $k eq 'UP' ) {
                    my $next = $selected;
                    for ( 1 .. $#entries ) {
                        $next = ( $next - 1 ) % @entries;
                        if ( !is_disabled( $entries[$next]{node} ) ) {
                            $selected = $next;
                            last;
                        }
                    }
                }
                elsif ( $k eq 'DOWN' ) {
                    my $next = $selected;
                    for ( 1 .. $#entries ) {
                        $next = ( $next + 1 ) % @entries;
                        if ( !is_disabled( $entries[$next]{node} ) ) {
                            $selected = $next;
                            last;
                        }
                    }
                }
                elsif ( $k eq 'SPACE' ) {
                    my $cur = $entries[$selected]{node};
                    $cur->{val} = $cur->{val} ? 0 : 1 unless is_disabled($cur);
                }
                elsif ( $k eq 'ENTER' ) {
                    return { map { $_->{id} => $is_active->($_) } @flat_nodes };
                }
            }
        }

        method _flatten_deps( $node, $prefix = '', $is_last = 1, $is_root = 1 ) {
            my @list;
            my $has_children = ( $node->{deps} && @{ $node->{deps} } > 0 );
            $node->{collapsed} //= 0;
            my $branch       = '';
            my $child_prefix = $prefix;
            if ( !$is_root ) {
                $branch = $is_last ? $self->sym('branch_last') : $self->sym('branch_item');
                $child_prefix .= $is_last ? $self->sym('branch_none') : $self->sym('branch_vert');
            }
            push @list, { node => $node, prefix => $prefix . $branch, has_children => $has_children };
            if ( $has_children && !$node->{collapsed} ) {
                my $children = $node->{deps};
                for my $i ( 0 .. $#$children ) {
                    my $last = ( $i == $#$children );
                    push @list, $self->_flatten_deps( $children->[$i], $child_prefix, $last, 0 );
                }
            }
            return @list;
        }

        method show_deps( $root, $use_alt = 0 ) {
            return 1 unless $self->is_interactive();
            $self->enter_alt_screen() if $use_alt;
            $self->enable_raw();
            $self->hide_cursor();

            # Summary Counts
            my %counts = ( install => 0, upgrade => 0, installed => 0 );
            my @queue  = ($root);
            while (@queue) {
                my $n  = shift @queue;
                my $st = lc( $n->{status} // 'install' );
                $counts{$st}++ if exists $counts{$st};
                push @queue, @{ $n->{deps} // [] };
            }
            my $summary = sprintf '%s (%d to install, %d to upgrade, %d cached/system)', $self->bold( "Plan for " . $self->cyan( $root->{name} ) ),
                $counts{install}, $counts{upgrade}, $counts{installed};
            my $selected       = 0;
            my $scroll_offset  = 0;
            my $rendered_lines = 0;
            my $show_details   = 1;
            while (1) {
                my @flat = $self->_flatten_deps($root);
                $selected = $#flat if $selected > $#flat;
                $selected = 0      if $selected < 0;
                my ( $term_rows, $term_cols ) = $self->get_size();
                my $fixed_overhead = $show_details                        ? 11                               : 6;
                my $max_window     = $term_rows > ( $fixed_overhead + 4 ) ? ( $term_rows - $fixed_overhead ) : 6;
                if ( $selected < $scroll_offset ) {
                    $scroll_offset = $selected;
                }
                elsif ( $selected >= $scroll_offset + $max_window ) {
                    $scroll_offset = $selected - $max_window + 1;
                }
                if ( $#flat < $max_window ) {
                    $scroll_offset = 0;
                }
                elsif ( $scroll_offset + $max_window > scalar(@flat) ) {
                    $scroll_offset = scalar(@flat) - $max_window;
                    $scroll_offset = 0 if $scroll_offset < 0;
                }
                if ( $rendered_lines > 0 && !$use_alt ) {
                    print "\e[${rendered_lines}A";
                }
                elsif ($use_alt) {
                    print "\e[H";
                }
                my $lines_drawn = 0;
                #
                say "\r\e[2K$summary";
                say "\r\e[2K" . $self->gray( sprintf '  %-30s %-12s %-8s %-16s %s', qw[PACKAGE VERSION TYPE SOURCE STATUS] );
                say "\r\e[2K" . $self->gray( $self->sym('rule_char') x 80 );
                $lines_drawn += 3;
                #
                my $end_idx = ( $scroll_offset + $max_window - 1 ) < $#flat ? ( $scroll_offset + $max_window - 1 ) : $#flat;
                for my $i ( $scroll_offset .. $end_idx ) {
                    my $entry  = $flat[$i];
                    my $n      = $entry->{node};
                    my $is_sel = ( $i == $selected );
                    my $icon
                        = $entry->{has_children} ? ( $n->{collapsed} ? $self->sym('node_close') : $self->sym('node_open') ) : $self->sym('node_leaf');
                    my $pkg_col = $entry->{prefix} . $icon . $n->{name};
                    $pkg_col = substr( $pkg_col, 0, 27 ) . "..." if length($pkg_col) > 30;
                    my $st = lc( $n->{status} // 'install' );
                    my $badge
                        = $st eq 'install' ? $self->green('[INSTALL]') :
                        $st eq 'upgrade'   ? $self->yellow('[UPGRADE]') :
                        $st eq 'installed' ? $self->gray('[CACHED]') :
                        $st eq 'system'    ? $self->magenta('[SYSTEM]') :
                        '[' . $st . ']';
                    my $type_str = sprintf '%-8s', $n->{type} // 'local';
                    $type_str = ( $n->{type} // '' ) eq 'system' ? $self->magenta($type_str) : $self->cyan($type_str);
                    my $cell = sprintf '  %-30s', $pkg_col;
                    print "\r\e[2K" . ( $is_sel ? $self->rev($cell) : $cell );
                    printf " %-12s %s %-16s %s\n", $n->{version} // 'latest', $type_str, $n->{source} // 'default', $badge;
                    $lines_drawn++;
                }

                # Scroll indicator
                my $above      = $scroll_offset;
                my $below      = $#flat - $end_idx;
                my $scroll_msg = '';
                $scroll_msg .= $self->sym('scroll_up') . " $above more above  " if $above > 0;
                $scroll_msg .= $self->sym('scroll_down') . " $below more below" if $below > 0;
                say "\r\e[2K" . $self->dim( '  ' . $scroll_msg );
                $lines_drawn++;

                # Details
                if ( $show_details && @flat ) {
                    my $cur        = $flat[$selected]->{node};
                    my @prereqs    = map { $_->{name} } @{ $cur->{deps} // [] };
                    my $prereq_str = @prereqs ? join( ', ', @prereqs ) : 'none';
                    say "\r\e[2K" . $self->gray( $self->sym('rule_char') x 80 );
                    printf "\r\e[2K  %s (%s)\n", $self->bold( "Details: " . $self->cyan( $cur->{name} ) ),
                        ( $cur->{license} // 'Proprietary / Unknown' );
                    printf "\r\e[2K    %s %-18s %s %-20s %s %s\n", $self->gray("Required:"), ( $cur->{req_version} // '*' ), $self->gray('Source:'),
                        ( $cur->{source} // 'repo' ), $self->gray('Size:'), ( $cur->{size} // 'n/a' );
                    printf "\r\e[2K    %s %s\n", $self->gray('Prereqs:'), $prereq_str;
                    $lines_drawn += 4;
                }

                # Footer
                say "\r\e[2K" . $self->gray( $self->sym('rule_char') x 80 );
                say "\r\e[2K " . $self->gray('[↑/↓] Navigate  [SPACE] Toggle  [c/ENTER] Continue  [d] Details  [q] Abort');
                $lines_drawn += 2;

                # Clear contraction diff (eliminates ghost lines on branch collapse & 'd' toggle)
                if ( $rendered_lines > $lines_drawn ) {
                    my $diff = $rendered_lines - $lines_drawn;
                    say "\r\e[2K" for 1 .. $diff;
                    print "\e[${diff}A";
                }
                $rendered_lines = $lines_drawn;
                my $k = $self->read_key();
                exit 1 if $k eq 'CTRL_C';
                if ( $k eq 'UP' ) {
                    $selected--;
                }
                elsif ( $k eq 'DOWN' ) {
                    $selected++;
                }
                elsif ( $k eq 'SPACE' ) {
                    my $cur = $flat[$selected];
                    $cur->{node}{collapsed} = !$cur->{node}{collapsed} if $cur->{has_children};
                }
                elsif ( $k eq 'LEFT' ) {
                    my $cur = $flat[$selected];
                    $cur->{node}{collapsed} = 1 if $cur->{has_children} && !$cur->{node}{collapsed};
                }
                elsif ( $k eq 'RIGHT' ) {
                    my $cur = $flat[$selected];
                    $cur->{node}{collapsed} = 0 if $cur->{has_children} && $cur->{node}{collapsed};
                }
                elsif ( $k eq 'd' ) {
                    $show_details = !$show_details;
                }
                elsif ( $k eq 'c' || $k eq 'ENTER' ) {
                    $self->leave_alt_screen() if $use_alt;
                    say '';
                    return 1;
                }
                elsif ( $k eq 'q' || $k eq 'ESC' ) {
                    $self->leave_alt_screen() if $use_alt;
                    say '';
                    return 0;
                }
            }
        }

        method task_reset() {
            $tasks               = [];
            $task_logs           = [];
            $task_spinner_idx    = 0;
            $task_rendered_lines = 0;
        }

        method task_add( $id, $label ) {
            push @$tasks, { id => $id, label => $label, status => 'wait', detail => '' };
        }

        method task_update( $id, $status, $detail = '' ) {
            for my $t (@$tasks) {
                if ( $t->{id} eq $id ) {
                    if ( !$self->is_interactive() ) {
                        my $tag
                            = $status eq 'pass' ? $self->green( $self->sym('pass_icon') ) :
                            $status eq 'fail'   ? $self->red( $self->sym('fail_icon') ) :
                            $status eq 'run'    ? $self->yellow('[RUN]') :
                            '[WAIT]';
                        say "$tag $t->{label} $detail";
                    }
                    $t->{status} = $status;
                    $t->{detail} = $detail;
                    return;
                }
            }
        }

        method task_log($msg) {
            if ( !$self->is_interactive() ) {
                say '    » ' . $msg;
                return;
            }
            push @$task_logs, $msg;
            shift @$task_logs if scalar(@$task_logs) > $task_max_logs;
        }

        method task_render() {
            return unless $self->is_interactive();
            print "\e[${task_rendered_lines}A" if $task_rendered_lines > 0;
            my $lines_drawn = 0;
            my $frames      = $self->spinner_frames();
            $task_spinner_idx = ( $task_spinner_idx + 1 ) % scalar(@$frames);
            my $spin = $frames->[$task_spinner_idx];
            for my $t (@$tasks) {
                print "\r\e[2K";
                if ( $t->{status} eq 'run' ) {
                    say '  ' . $self->yellow($spin) . " $t->{label} " . $self->gray( $t->{detail} );
                }
                elsif ( $t->{status} eq 'pass' ) {
                    say '  ' . $self->green( $self->sym('pass_icon') ) . " $t->{label} " . $self->green( $t->{detail} );
                }
                elsif ( $t->{status} eq 'fail' ) {
                    say '  ' . $self->red( $self->sym('fail_icon') ) . " $t->{label} " . $self->red( $t->{detail} );
                }
                else {
                    say '  ' . $self->gray( $self->sym('wait_icon') . " $t->{label}" );
                }
                $lines_drawn++;
            }
            say "\r\e[2K" . $self->gray( $self->sym('rule_char') x 60 );
            $lines_drawn++;
            for my $i ( 0 .. $task_max_logs - 1 ) {
                print "\r\e[2K";
                if ( $i < scalar(@$task_logs) ) {
                    print '  ' . $self->dim("» $task_logs->[$i]") . "\n";
                }
                else {
                    print "\n";
                }
                $lines_drawn++;
            }
            $task_rendered_lines = $lines_drawn;
        }

        method task_finish() {
            print "\n" if $self->is_interactive();
        }
    }
    #
    class Xeno::Tool { }

    class Xeno::Tool::autoconf : isa(Xeno::Tool) { }

    class Xeno::Tool::bazel : isa(Xeno::Tool) { }

    class Xeno::Tool::cmake : isa(Xeno::Tool) { }

    class Xeno::Tool::gn : isa(Xeno::Tool) { }

    class Xeno::Tool::jom : isa(Xeno::Tool) { }

    class Xeno::Tool::make : isa(Xeno::Tool) { }

    class Xeno::Tool::meson : isa(Xeno::Tool) { }

    class Xeno::Tool::msbuild : isa(Xeno::Tool) { }

    class Xeno::Tool::ninja : isa(Xeno::Tool) { }

    class Xeno::Tool::nmake : isa(Xeno::Tool) { }

    class Xeno::Tool::scons : isa(Xeno::Tool) { }

    class Xeno::Tool::xmake : isa(Xeno::Tool) { }

    class Xeno::Source {
        use File::Spec ();
        use HTTP::Tiny;
        #
        field $offline = 0;
        field $os;
        field $tmp;
        field $web : reader = Xeno::Fetch->new;
        #
        method find_package( $pkg, %opt ) {...}
        method install_package($pkg)      {...}
        method search_package($query)     {...}
        #
        field $cmd_runner : param = undef;
        field $bin_path : param : reader = undef;

        method find_bin ($bin) {
            return $bin_path if defined $bin_path && $bin_path ne '';
            #
            my $sep  = $^O eq 'MSWin32' ? ';' : ':';
            my @exts = ('');
            if ( $^O eq 'MSWin32' && $bin !~ /\.[A-Za-z0-9]+\z/ ) {
                my $pathext = $ENV{PATHEXT} // '.COM;.EXE;.BAT;.CMD';
                @exts = ( '', split /;/, $pathext );
            }
            for my $dir ( split /\Q$sep\E/, ( $ENV{PATH} // '' ) ) {
                next unless defined $dir && $dir ne '';
                for my $ext (@exts) {
                    my $p = File::Spec->catfile( $dir, "$bin$ext" );
                    return $p if -f $p && !-d $p && ( -x $p || ( $^O eq 'MSWin32' && $ext ne '' ) );
                }
            }
            return undef;
        }

        method capture (@cmd) {
            if ( ref($cmd_runner) eq 'CODE' ) {
                return $cmd_runner->( 'capture', \@cmd );
            }
            open my $old_err, '>&', \*STDERR;
            open STDERR,      '>',  File::Spec->devnull;
            my $ok = open my $fh, '-|', @cmd;
            open STDERR, '>&', $old_err if $old_err;
            return ( '', -1 ) unless $ok;
            #
            local $/;
            my $out = <$fh> // '';
            close $fh;
            return ( $out, $? >> 8 );
        }
    }

    class Xeno::Source::apt : isa(Xeno::Source) { }

    class Xeno::Source::brew : isa(Xeno::Source) { }

    class Xeno::Source::cargo : isa(Xeno::Source) { }

    class Xeno::Source::clib : isa(Xeno::Source) { }

    class Xeno::Source::cmake : isa(Xeno::Source) { }

    class Xeno::Source::cpan : isa(Xeno::Source) { }

    class Xeno::Source::conan : isa(Xeno::Source) { }

    class Xeno::Source::conda : isa(Xeno::Source) { }

    class Xeno::Source::chogo : isa(Xeno::Source) { }

    class Xeno::Source::dub : isa(Xeno::Source) { }

    class Xeno::Source::github : isa(Xeno::Source) { }

    class Xeno::Source::kotlin : isa(Xeno::Source) { }

    class Xeno::Source::nimble : isa(Xeno::Source) { }

    class Xeno::Source::nix : isa(Xeno::Source) { }

    class Xeno::Source::nuget : isa(Xeno::Source) { }

    class Xeno::Source::pacman : isa(Xeno::Source) { }

    class Xeno::Source::pkg : isa(Xeno::Source) { }

    class Xeno::Source::pkgconfig : isa(Xeno::Source) { }

    class Xeno::Source::portage : isa(Xeno::Source) { }

    class Xeno::Source::scoop : isa(Xeno::Source) { }

    class Xeno::Source::system : isa(Xeno::Source) { }

    class Xeno::Source::vcpkg : isa(Xeno::Source) { }

    class Xeno::Source::winget : isa(Xeno::Source) { }

    class Xeno::Source::xmake : isa(Xeno::Source) {
        use JSON::PP;
        sub _location() {return}
        field $json = JSON::PP->new->ascii->pretty->allow_nonref;
        #
        # Platform & architecture normalization
        my sub normalize_plat ($p) {
            return undef unless defined $p && $p ne '';
            my $lp = lc trim($p);
            return 'macosx'   if $lp =~ /\A(?:macos|darwin|osx)\z/;
            return 'iphoneos' if $lp =~ /\A(?:ios)\z/;
            return 'windows'  if $lp =~ /\A(?:win32|win64|win)\z/;
            return $lp;
        }
        my sub normalize_arch ($a) {
            return undef unless defined $a && $a ne '';
            my $la = lc trim($a);
            return 'x86_64' if $la =~ /\A(?:x64|amd64)\z/;
            return 'i386'   if $la =~ /\A(?:x86|i686)\z/;
            return 'arm64'  if $la =~ /\A(?:aarch64|arm64-v8a)\z/;
            return 'armv7'  if $la =~ /\A(?:armeabi-v7a|armv7-a|armv7s)\z/;
            return $la;
        }
        my sub arch_matches ( $req_arch, @supported ) {
            my $target = normalize_arch($req_arch);
            for my $cand (@supported) {
                return true if lc($cand) eq lc($req_arch);
                return true if normalize_arch($cand) eq $target;
                return true if $target eq 'arm64' && $cand =~ /arm64/i;
            }
            return false;
        }
        #
        method filter( $pkg, %opts ) {
            return () unless defined $pkg && ref($pkg) eq 'HASH';

            # Clone package hash so we don't mutate cached raw responses
            my $res = {%$pkg};

            # Platform filtering (`plat`)
            my $target_plat = normalize_plat( ref( $opts{plat} ) eq 'HASH' ? $opts{plat}{name} : $opts{plat} );
            if ( defined $target_plat && $target_plat ne '' ) {
                if ( my $platforms = $res->{platforms} ) {
                    if ( ref($platforms) eq 'HASH' && scalar keys %$platforms ) {

                        # Match direct platform key or 'cross'
                        my $matched_key
                            = exists $platforms->{$target_plat}      ? $target_plat :
                            exists $platforms->{ lc( $opts{plat} ) } ? lc( $opts{plat} ) :
                            exists $platforms->{cross}               ? 'cross' :
                            undef;
                        return () unless defined $matched_key;
                        $target_plat = $matched_key;
                    }
                }
                $res->{plat} = $target_plat;
            }
            #
            # Architecture filtering (`arch`)
            if ( defined $opts{arch} && $opts{arch} ne '' ) {
                my $target_arch = $opts{arch};
                if ( my $platforms = $res->{platforms} ) {
                    if ( ref($platforms) eq 'HASH' ) {
                        if ( defined $target_plat && exists $platforms->{$target_plat} ) {
                            my $supported = $platforms->{$target_plat};
                            if ( ref($supported) eq 'ARRAY' ) {
                                return () unless arch_matches( $target_arch, @$supported );
                            }
                        }
                        elsif ( !defined $target_plat ) {

                            # If no platform was specified, ensure arch exists anywhere
                            my @all_archs = map { ref($_) eq 'ARRAY' ? @$_ : () } values %$platforms;
                            return () unless arch_matches( $target_arch, @all_archs );
                        }
                    }
                }
                $res->{arch} = $target_arch;
            }

            # Version constraint (`version`)
            if ( defined $opts{version} && $opts{version} ne '' ) {
                my @candidates = ( $res->{versions} && ref( $res->{versions} ) eq 'ARRAY' ) ? $res->{versions}->@* : ();
                push @candidates, $res->{latest_version} if !@candidates && $res->{latest_version};
                return () unless @candidates;
                try {
                    my $constraint   = Xeno::Version::Constraint->parse( $opts{version} );
                    my $best_version = $constraint->select_best(@candidates);
                    return () unless defined $best_version;    # No versions satisfy the constraint!
                    $res->{version}         = "$best_version";
                    $res->{matched_version} = $best_version;
                }
                catch ($e) {
                    return ()
                };
            }
            else {
                # Fall back to latest available version
                $res->{version} //= $res->{latest_version} // ( $res->{versions} ? $res->{versions}[-1] : undef );
            }

            # System package filtering (`system`)
            if ( $opts{system} ) {
                my $has_extsource = ( $res->{extsources} && ref( $res->{extsources} ) eq 'ARRAY' && @{ $res->{extsources} } > 0 );
                my $has_probe     = ( $opts{links} || $opts{includes} || $opts{linkdirs} || $opts{includedirs} );

                # If system-only is requested, ensure package has extsources or probing metadata
                return () unless $has_extsource || $has_probe;
                $res->{is_system} = true;
            }

            # Configs resolution (`configs`)
            my %resolved_configs;
            if ( my $pkg_configs = $res->{configs} ) {
                if ( ref($pkg_configs) eq 'ARRAY' ) {
                    for my $cfg (@$pkg_configs) {
                        $resolved_configs{ $cfg->{name} } = $cfg->{default} if exists $cfg->{default};
                    }
                }
            }
            if ( defined $opts{configs} && ref( $opts{configs} ) eq 'HASH' ) {
                for my ( $k, $v )( $opts{configs}->%* ) {
                    $resolved_configs{$k} = $v;
                }
            }
            $res->{resolved_configs} = \%resolved_configs;

            # Build mode & context metadata
            $res->{mode}        = $opts{mode} // 'release';
            $res->{source_type} = $res->{is_system} ? 'system' : 'local';
            return $res;
        }

        method find_package( $name, %opts ) {
            try {
                my $file    = $self->web->fetch( 'https://packages.xmake.io/data/packages/' . $name . '.json' );
                my $content = do {
                    open my $fh, '<:encoding(UTF-8)', $file or die "Cannot open file: $!";
                    local $/;    # Sets $/ to undef locally
                    <$fh>;
                };
                warn $content;
                return $self->filter( +{ $json->decode($content)->%*, provider => 'xrepo' }, %opts );
            }
            catch ($e) { }
        }

        method search_package ( $query, %opts ) {
            try {
                my $file    = $self->web->fetch('https://packages.xmake.io/data/index.json');
                my $content = do {
                    open my $fh, '<:encoding(UTF-8)', $file or die "Cannot open file: $!";
                    local $/;    # Sets $/ to undef locally
                    <$fh>;
                };

                # ddx $content;
                my $packages = $json->decode($content);

                # ddx $packages;
                # warn $packages->{count};
                # warn $packages->{generated_at};
                map { $_->{provider} = 'xrepo'; $_ }
                    map { $self->filter( $_, %opts ) }
                    grep { $_->{name} =~ m[$query]i || $_->{description} // '' =~ m[\b${query}\b]i } $packages->{packages}->@*;
            }
            catch ($e) { warn $e }
        }
    }

    class Xeno::Source::yum : isa(Xeno::Source) { }

    class Xeno::Source::zypper : isa(Xeno::Source) { }
}
#
use Data::Dump;
my $mgr = Xeno::Source::xmake->new;

# 1.0.x does not exist for SDL3 so
my $p1 = $mgr->find_package( 'libsdl3', plat => 'iphoneos', arch => 'arm64', version => '1.0.x' );
ddx $p1;    # undef

# Matching version constraint (^3.4 resolves to 3.4.20)
my $p2 = $mgr->find_package( 'libsdl3', plat => 'iphoneos', arch => 'arm64', version => '^3.4', mode => 'debug' );
ddx $p2->{version};             # "3.4.20"
ddx $p2->{plat};                # "iphoneos"
ddx $p2->{arch};                # "arm64"
ddx $p2->{resolved_configs};    # { wayland => undef, wayland_shared => 1, x11 => 1, x11_shared => 1 }

# Unsupported architecture on iphoneos -> Returns undef
my $p3 = $mgr->find_package(
    'libsdl3',
    plat => 'iphoneos',
    arch => 'riscv64'           # Not in ["arm64", "x86_64"]
);
ddx $p3;                        # undef

#__END__
#ddx Xeno::Source::xmake->new->search_package('sdl');
ddx Xeno::Source::xmake->new->find_package('libsdl3');
ddx Xeno::Source::xmake->new->find_package( 'libsdl3', plat => 'fake' );

# ddx Xeno::Source::xmake->new->find_package('libsdl3fdsa');
#__END__
#
my $term = Xeno::UX->new();
print $term->bold( $term->magenta('=== Xeno Build Engine ===') ) . "\n\n";
#
my $target = $term->ask_string( 'Target Triple', 'x86_64-linux-gnu' );
#
my $is_debug = $term->ask_bool( 'Enable Debug Instrumentation?', false );
#
my $toolchain
    = $term->select( 'Select Compiler Toolchain:', 'LLVM/Clang 18.1 (System Default)', 'GCC 14.1 (System Toolchain)', 'Zig C++ Embedded Toolchain' );
#
my $features = $term->toggle_tree(
    'Configure Features:',
    [   {   id       => 'crypto',
            label    => 'OpenSSL Engine',
            val      => true,
            children => [
                {   id       => 'tls',
                    label    => 'TLS Protocols',
                    val      => true,
                    children => [
                        {   id       => 'tls13',
                            label    => 'TLS 1.3 Ciphers',
                            val      => true,
                            children => [ { id => 'kyber', label => 'Post-Quantum (ML-KEM/Kyber)', val => false } ]
                        },
                        { id => 'tls12', label => 'TLS 1.2 Legacy', val => false }
                    ]
                },
                { id => 'asm', label => 'AVX-512 Assembly Accelerators', val => true }
            ]
        },
        { id => 'zlib', label => 'zlib-ng Fast Compression', val => true }
    ]
);
use Data::Dump;
ddx $features;
#
my $gtk_tree = {
    name        => 'libgtk',
    version     => '3.24.41',
    req_version => '^3.24',
    source      => 'xrepo-official',
    type        => 'local',
    status      => 'install',
    size        => '18.4 MB',
    license     => 'LGPL-2.1',
    deps        => [
        {   name        => 'cairo',
            version     => '1.18.0',
            req_version => '>= 1.16',
            source      => 'xrepo-official',
            type        => 'local',
            status      => 'installed',
            size        => '3.2 MB',
            license     => 'LGPL-2.1',
            deps        => [
                {   name        => 'pixman',
                    version     => '0.42.2',
                    req_version => '>= 0.40',
                    source      => 'system/apt',
                    type        => 'system',
                    status      => 'installed',
                    size        => '640 KB',
                    license     => 'MIT'
                },
                {   name        => 'libpng',
                    version     => '1.6.40',
                    req_version => '>= 1.6',
                    source      => 'xrepo-official',
                    type        => 'local',
                    status      => 'installed',
                    size        => '1.1 MB',
                    license     => 'libpng-2.0'
                }
            ]
        },
        {   name        => 'glib',
            version     => '2.78.3',
            req_version => '>= 2.70',
            source      => 'xrepo-official',
            type        => 'local',
            status      => 'upgrade',
            size        => '9.8 MB',
            license     => 'LGPL-2.1',
            deps        => [
                {   name        => 'pcre2',
                    version     => '10.42',
                    req_version => '>= 10.30',
                    source      => 'system/apt',
                    type        => 'system',
                    status      => 'installed',
                    size        => '1.8 MB',
                    license     => 'BSD-3-Clause'
                }
            ]
        },
        {   name        => 'pango',
            version     => '1.51.0',
            req_version => '>= 1.50',
            source      => 'xrepo-official',
            type        => 'local',
            status      => 'install',
            size        => '4.2 MB',
            license     => 'LGPL-2.1',
            deps        => [
                {   name        => 'harfbuzz',
                    version     => '8.3.0',
                    req_version => '>= 8.0',
                    source      => 'xrepo-official',
                    type        => 'local',
                    status      => 'install',
                    size        => '5.6 MB',
                    license     => 'Old-MIT'
                },
                {   name        => 'fribidi',
                    version     => '1.0.13',
                    req_version => '*',
                    source      => 'system/apt',
                    type        => 'system',
                    status      => 'installed',
                    size        => '120 KB',
                    license     => 'LGPL-2.1'
                }
            ]
        }
    ]
};
say '';
my $proceed = $term->show_deps( $gtk_tree, 1 );
if ( !$proceed ) {
    say $term->red('Build aborted by user.');
    exit 0;
}
#
say $term->bold( $term->cyan('Starting Download & Build Pipeline...') );
$term->task_add( 'pango',    'pango 1.51.0' );
$term->task_add( 'harfbuzz', 'harfbuzz 8.3.0' );
$term->task_add( 'glib',     'glib 2.78.3' );
for my $tick ( 1 .. 45 ) {
    if ( $tick == 1 ) {
        $term->task_update( 'harfbuzz', 'run', '[fetching mirror]' );
        $term->task_log('GET https://repo.xmake.io/pkg/harfbuzz-8.3.0.tar.xz');
    }
    if ( $tick == 15 ) {
        $term->task_update( 'harfbuzz', 'run', '[compiling]' );
        $term->task_update( 'glib',     'run', '[linking]' );
        $term->task_log('CC src/hb-ot-layout.cc -O3 -march=native');
    }
    if ( $tick == 30 ) {
        $term->task_update( 'harfbuzz', 'pass', 'cached' );
        $term->task_update( 'pango',    'run',  '[mesonic build]' );
        $term->task_log('AR libharfbuzz.a');
        $term->task_log('CC pango/pango-layout.c -fPIC');
    }
    if ( $tick == 42 ) {
        $term->task_update( 'glib',  'pass', 'done (1.2s)' );
        $term->task_update( 'pango', 'pass', 'done (0.8s)' );
        $term->task_log("Artifacts generated in ./build/$target/");
    }
    $term->task_render();
    select undef, undef, undef, 0.05;
}
$term->task_finish();
#
print $term->green( $term->bold( $term->sym('pass_icon') . ' Success:' ) ) . ' Target environment ready for ' . $target;
