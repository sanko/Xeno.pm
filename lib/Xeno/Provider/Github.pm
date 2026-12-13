use v5.40;
use experimental qw[class builtin];
#
class Xeno::Provider::Github v0.0.1 : isa(Xeno::Provider) {
    use File::Basename qw[basename];
    use File::Copy    qw[copy];
    use File::Path    qw[make_path remove_tree];
    use File::Spec    ();
    use HTTP::Tiny    ();
    use Xeno::ABI     ();
    use Xeno::Receipt ();
    use Xeno::Spec    ();
    use Xeno::Store   ();
    use Xeno::Util    ();
    use Xeno::Version ();
    #
    field $token : param = undef;
    ADJUST {
        $token //= $ENV{GITHUB_TOKEN} // $ENV{GH_TOKEN};
    }
    method id ()             {'github'}
    method supports_cross () {true}
    method available ()      {true}
    my sub api_headers ($token) {
        my %h = ( 'User-Agent' => 'Xeno-PM (Perl v5.40)', 'Accept' => 'application/vnd.github.v3+json' );
        $h{Authorization} = "Bearer $token" if defined $token && $token ne '';
        return \%h;
    }

    # Scores candidate release assets for a target ABI (-1 means disqualified)
    method score_asset ( $fname, $abi ) {
        my $name = lc( $fname // '' );
        my $os   = $abi->os   // '';
        my $arch = $abi->arch // 'x86_64';
        my $crt  = $abi->libc // '';

        # Disqualify checksums, signatures, SBOMs, source packages
        return -1 if $name =~ /\.(?:sha\d*|md5|asc|sig|pem|txt|sbom|json)\z/i;
        return -1 if $name =~ /\b(?:source|src)\b/i && $name !~ /\b(?:bin|binary)\b/i;
        my $score = 0;

        # OS match / penalty
        if ( $os eq 'windows' ) {
            return -1 if $name =~ /\b(?:linux|darwin|macos|osx|freebsd|android|ios)\b/i;
            if ( $name =~ /\b(?:win|windows|win64|win32|pc-windows)\b/i || $name =~ /\.exe\z/i ) {
                $score += 40;
            }
            else {
                return -1;
            }
        }
        elsif ( $os eq 'linux' ) {
            return -1 if $name =~ /\b(?:win|windows|darwin|macos|osx|freebsd|android|ios)\b/i;
            if ( $name =~ /\b(?:linux|unknown-linux)\b/i ) {
                $score += 40;
            }
            else {
                return -1;
            }
        }
        elsif ( $os =~ /\A(?:macosx|darwin)\z/ ) {
            return -1 if $name =~ /\b(?:win|windows|linux|freebsd|android)\b/i;
            if ( $name =~ /\b(?:darwin|macos|osx|apple-darwin)\b/i ) {
                $score += 40;
            }
            else {
                return -1;
            }
        }
        else {
            # Unknown/other target: reject assets that explicitly target a different OS
            return -1 if $name =~ /\b(?:win|windows|darwin|macos|osx|linux)\b/i;
        }

        # Architecture match / penalty
        if ( $arch eq 'x86_64' ) {
            return -1 if $name =~ /\b(?:aarch64|arm64|armv\d|i[3-6]86|x86_32)\b/i;
            if ( $name =~ /\b(?:x86_64|amd64|x64|64[-_]?bit)\b/i ) {
                $score += 40;
            }
        }
        elsif ( $arch eq 'arm64' ) {
            return -1 if $name =~ /\b(?:x86_64|amd64|x64|i[3-6]86)\b/i;
            if ( $name =~ /\b(?:arm64|aarch64)\b/i ) {
                $score += 40;
            }
            else {
                return -1;
            }
        }
        elsif ( $arch eq 'x86' ) {
            return -1 if $name =~ /\b(?:x86_64|amd64|x64|arm64|aarch64)\b/i;
            if ( $name =~ /\b(?:i[3-6]86|x86\b|32[-_]?bit|win32)\b/i ) {
                $score += 40;
            }
        }

        # Format & libc preferences
        if ( $name =~ /\.(?:tar\.gz|tgz|zip|tar\.xz|tar\.bz2|7z)\z/i ) {
            $score += 15;
            $score += 5 if $os eq 'windows' && $name =~ /\.zip\z/i;
            $score += 5 if $os ne 'windows' && $name =~ /\.(?:tar\.gz|tgz)\z/i;
        }
        elsif ( $name =~ /\.exe\z/i || $name !~ /\./ ) {
            $score += 10;
        }
        if ( $crt eq 'musl' ) {
            $score += 10 if $name =~ /musl/i;
            $score -= 10 if $name =~ /gnu/i;
        }
        elsif ( $crt eq 'gnu' ) {
            $score += 10 if $name =~ /gnu/i;
            $score -= 10 if $name =~ /musl/i;
        }
        elsif ( $crt eq 'msvc' ) {
            $score += 10 if $name =~ /msvc/i;
            $score -= 5  if $name =~ /(?:gnu|mingw)/i;
        }
        elsif ( $crt eq 'mingw' || $crt eq 'ucrt' || $crt eq 'msvcrt' ) {
            $score += 10 if $name =~ /(?:gnu|mingw)/i;
            $score -= 5  if $name =~ /msvc/i;
        }
        return $score;
    }
    my sub clean_tag_version ($tag) {
        return undef unless defined $tag && $tag =~ /\S/;
        my $v = $tag;
        $v =~ s/\A[^\d]*//;
        return $v =~ /\A\d/ ? $v : $tag;
    }

    method _fetch_releases ($repo) {
        my $url = "https://api.github.com/repos/$repo/releases";
        my $res = $self->http_client->get( $url, { headers => api_headers($token) } );
        if ( !$res->{success} ) {
            die "GitHub API error for '$repo': HTTP " . ( $res->{status} // '?' ) . ' ' . ( $res->{reason} // '' ) . "\n";
        }
        my $releases;
        try { $releases = Xeno::Util::decode_json( $res->{content}, utf8 => true ) } catch ($e) {
            die "Failed to parse GitHub API JSON for '$repo': $e\n";
        };
        die "Unexpected GitHub API response for '$repo'\n" unless ref($releases) eq 'ARRAY';
        return $releases;
    }

    method info ( $spec, %opts ) {
        $spec = Xeno::Spec->parse($spec) unless $spec isa Xeno::Spec;
        my $repo = $spec->name;
        die "github:: provider expects 'owner/repo' (got '$repo')\n" unless $repo =~ m{\A[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+\z};
        my $abi      = $opts{abi} // Xeno::ABI->host_abi;
        my $releases = $self->_fetch_releases($repo);
        return undef unless $releases->@*;
        my @matched;
        for my $rel ( $releases->@* ) {
            next if $rel->{draft};
            my $tag = $rel->{tag_name} // next;
            my $ver = clean_tag_version($tag);
            next unless defined $ver;
            if ( !$spec->has_version || $spec->matches_version($ver) ) {
                push @matched, { release => $rel, version => $ver };
            }
        }
        return undef unless @matched;
        @matched = sort { Xeno::Version::compare( $b->{version}, $a->{version} ) } @matched;
        for my $m (@matched) {
            my $rel    = $m->{release};
            my $ver    = $m->{version};
            my $assets = $rel->{assets} // [];
            next unless @$assets;
            my ( $best_asset, $best_score ) = ( undef, -1 );
            for my $ast (@$assets) {
                my $score = $self->score_asset( $ast->{name}, $abi );
                if ( $score > $best_score ) {
                    ( $best_asset, $best_score ) = ( $ast, $score );
                }
            }
            next unless $best_score > 0 && defined $best_asset;
            return Xeno::Receipt->new(
                name     => $repo,
                version  => $ver,
                kind     => 'binary',
                source   => 'sandbox',
                provider => $self->id,
                abi_key  => $abi->abi_key('binary'),
                env      => {
                    XENO_ASSET_NAME => $best_asset->{name},
                    XENO_ASSET_URL  => $best_asset->{browser_download_url},
                    XENO_HOMEPAGE   => $rel->{html_url} // "https://github.com/$repo"
                }
            );
        }
        return undef;
    }

    method _collect_binaries ( $root, $short, $stage_bin, $seen = {} ) {
        return unless defined $root && -d $root;
        opendir my $dh, $root or return;
        my @entries = grep { $_ ne '.' && $_ ne '..' } readdir $dh;
        closedir $dh;
        for my $e (@entries) {
            my $p = File::Spec->catfile( $root, $e );
            if ( -d $p ) {
                next if $e eq '.' || $e eq '..';
                $self->_collect_binaries( $p, $short, $stage_bin, $seen );
                next;
            }
            next unless -f $p;
            my $is_exec = ( $e =~ /\.(?:exe|com|bat|cmd)\z/i ) || -x $p || $e eq $short || $e eq "$short.exe";
            my $is_lib  = $e =~ /\.(?:dll|so(?:\.\d+)*|dylib)\z/i;
            next unless $is_exec || $is_lib;
            my $dst = File::Spec->catfile( $stage_bin, $e );
            next if $seen->{$dst}++;
            copy( $p, $dst ) or die "Failed to copy '$p' to '$dst': $!\n";
            chmod 0755, $dst if $^O ne 'MSWin32' && $is_exec;
        }
        return;
    }

    method install ( $spec, %opts ) {
        $spec = Xeno::Spec->parse($spec) unless $spec isa Xeno::Spec;
        my $repo = $spec->name;
        my $abi  = $opts{abi}                  // Xeno::ABI->host_abi;
        my $info = $self->info( $spec, %opts ) // die "No compatible GitHub release asset found for '$repo' on " . $abi->os . '-' . $abi->arch . "\n";
        my $url   = $info->env->{XENO_ASSET_URL}  // die "Missing GitHub asset URL for '$repo'\n";
        my $fname = $info->env->{XENO_ASSET_NAME} // basename($url);
        my $ver   = $info->version                // '0.0.0';
        my ( undef, $short ) = split m{/}, $repo, 2;
        my $digest = $self->store->compute_digest(
            name        => $repo,
            version     => $ver,
            kind        => 'binary',
            abi         => $abi,
            recipe_hash => "github:$url",
            options     => {}
        );
        my $work  = $self->store->prepare_work($digest);
        my $stage = $work->{stage};
        my $bin   = File::Spec->catdir( $stage, 'bin' );
        Xeno::Util::ensure_dir($bin);
        my $is_archive = $fname =~ /\.(?:tar\.gz|tgz|zip|tar\.xz|txz|tar\.bz2|tbz2?|tar|7z)\z/i;

        if ($is_archive) {
            my $extract = File::Spec->catdir( $work->{root}, 'extract' );
            $self->fetch->fetch_and_extract( $url, $extract, filename => $fname, strip_components => 0 );
            my @top = do {
                opendir my $dh, $extract or die "Cannot read extraction directory '$extract': $!\n";
                my @e = grep { $_ ne '.' && $_ ne '..' } readdir $dh;
                closedir $dh;
                @e;
            };
            my $content_root = ( @top == 1 && -d File::Spec->catdir( $extract, $top[0] ) ) ? File::Spec->catdir( $extract, $top[0] ) : $extract;
            my %seen;
            $self->_collect_binaries( $content_root, $short, $bin, \%seen );
            die "GitHub asset '$fname' for '$repo' did not contain any executable or shared library\n" unless %seen;
        }
        else {
            my $target = File::Spec->catfile( $bin, ( $abi->is_windows && $short !~ /\.exe\z/i ) ? "$short.exe" : $short );
            $self->fetch->download( $url, $target );
            chmod 0755, $target if !$abi->is_windows;
        }
        my $receipt = Xeno::Receipt->new(
            name        => $repo,
            version     => $ver,
            kind        => 'binary',
            source      => 'sandbox',
            provider    => $self->id,
            abi_key     => $abi->abi_key('binary'),
            digest      => $digest,
            prefix      => $stage,
            bin_dirs    => [$bin],
            recipe_hash => "github:$url",
            env         => {
                XENO_ASSET_URL  => $url,
                XENO_ASSET_NAME => $fname,
                ( $info->env->{XENO_HOMEPAGE} ? ( XENO_HOMEPAGE => $info->env->{XENO_HOMEPAGE} ) : () )
            },
            options => {}
        );
        my $promoted = $self->store->promote( $stage, $receipt );
        remove_tree( $work->{root} ) if -d $work->{root};
        return $promoted;
    }
};
#
1;

=encoding utf-8

=head1 NAME

Xeno::Provider::Github - Pure-Perl GitHub Releases asset scorer and installer

=head1 SYNOPSIS


    xeno info github::Kitware/CMake
    xeno install github::BurntSushi/ripgrep@^14.0

    # Or from within a module:
    use v5.40;
    use Xeno::ABI;
    use Xeno::Provider::Github;

    my $gh  = Xeno::Provider::Github->new( token => $ENV{GITHUB_TOKEN} );
    my $abi = Xeno::ABI->host_abi;

    my $info    = $gh->info( 'jqlang/jq@1.7.1', abi => $abi );
    my $receipt = $gh->install( 'jqlang/jq@1.7.1', abi => $abi );

=head1 DESCRIPTION

Pure-Perl sandboxed provider for C<github::owner/repo> releases. Fetches release metadata from the GitHub API (honoring
C<$ENV{GITHUB_TOKEN}> / C<$ENV{GH_TOKEN}>), scores candidate release assets against target L<Xeno::ABI> (OS,
architecture, archive format, and C<musl>/C<gnu>/C<msvc>/C<mingw> CRT hints), extracts archives or stages bare
executables, and promotes executables and shared libraries into L<Xeno::Store>.

=head1 SEE ALSO

L<Xeno::Provider>, L<Xeno::Fetch>, L<Xeno::ABI>

=head1 AUTHOR

Sanko Robinson - L<https://github.com/sanko>

=head1 COPYRIGHT

Copyright (C) 2026 by Sanko Robinson.

This library is free software; you can redistribute it and/or modify it under the terms of the Artistic License 2.0.

=cut
