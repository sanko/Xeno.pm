use v5.40;
use Archive::Tar;
use Digest::SHA qw[sha256_hex];
use File::Spec;
use File::Temp qw[tempdir];
use Test2::V1 -ipP;
use blib;
use Xeno::ABI;
use Xeno::Build;
use Xeno::Fetch;
use Xeno::Resolver;
use Xeno::Store;
use Xeno::Util qw[ensure_dir write_text write_bytes read_bytes];
#
subtest 'End-to-end build_plan: header_only, archive, custom + test_hook, and store caching' => sub {
    my $tmp        = tempdir( CLEANUP => 1 );
    my $recipe_dir = File::Spec->catdir( $tmp, 'recipes' );
    my $src_cache  = File::Spec->catdir( $tmp, 'src_archives' );
    my $store_dir  = File::Spec->catdir( $tmp, 'store' );
    ensure_dir($recipe_dir);
    ensure_dir($src_cache);

    # Create a real .tar.gz for header-only jsonpkg
    my $hdr_tgz = File::Spec->catfile( $src_cache, 'jsonpkg-1.0.0.tar.gz' );
    my $t1      = Archive::Tar->new;
    $t1->add_data( 'jsonpkg-1.0.0/include/json.hpp', "#pragma once\n" );
    $t1->write( $hdr_tgz, Archive::Tar::COMPRESS_GZIP() );
    my $hdr_sha = sha256_hex( read_bytes($hdr_tgz) );
    ( my $hdr_uri = File::Spec->rel2abs($hdr_tgz) ) =~ s{\\}{/}g;
    $hdr_uri = $hdr_uri =~ m{\A/} ? "file://$hdr_uri" : "file:///$hdr_uri";
    write_text( File::Spec->catfile( $recipe_dir, 'jsonpkg.pl' ), <<~"END" );
        name    'jsonpkg';
        kind    'header_only';
        driver  'header_only';
        add_version '1.0.0' => { url => '$hdr_uri', sha256 => '$hdr_sha', strip_components => 1 };
        END

    # Custom library recipe depending on jsonpkg + DESTDIR un-nesting + test hook
    my $test_ran = 0;
    write_text( File::Spec->catfile( $recipe_dir, 'mylib.pl' ), <<~'END' );
        name 'mylib';
        add_version '2.1.0' => {};
        add_deps 'jsonpkg@^1.0';
        on_install sub ($ctx) {
            my $inc = File::Spec::Functions::catdir( $ctx->stage_dir, 'usr', 'local', 'include' );
            my $lib = File::Spec::Functions::catdir( $ctx->stage_dir, 'usr', 'local', 'lib' );
            Xeno::Util::ensure_dir($inc);
            Xeno::Util::ensure_dir($lib);
            Xeno::Util::write_text( File::Spec::Functions::catfile( $inc, 'mylib.h' ), "/* mylib */\n" );
            my $lib_name = $ctx->is_windows && !$ctx->is_mingw ? 'mylib.lib' : 'libmylib.a';
            Xeno::Util::write_bytes( File::Spec::Functions::catfile( $lib, $lib_name ), 'AR' );
        };
        on_test sub ($ctx) {
            die "Missing mylib.h in stage" unless -f File::Spec::Functions::catfile( $ctx->stage_dir, 'include', 'mylib.h' );
            die "Missing jsonpkg dependency receipt" unless defined $ctx->dep('jsonpkg');
        };
        END

    # Add File::Spec::Functions inside the test recipe cleanly
    my $mylib_txt = "use File::Spec::Functions ();\n" . do { open my $fh, '<', File::Spec->catfile( $recipe_dir, 'mylib.pl' ); local $/; <$fh> };
    write_text( File::Spec->catfile( $recipe_dir, 'mylib.pl' ), $mylib_txt );
    my $abi      = Xeno::ABI->host_abi;
    my $store    = Xeno::Store->new( root_dir     => $store_dir );
    my $fetcher  = Xeno::Fetch->new( download_dir => File::Spec->catdir( $tmp, 'dl' ), offline => true );
    my $resolver = Xeno::Resolver->new( store => $store, target_abi => $abi, host_abi => $abi, no_system => true, recipe_dirs => [$recipe_dir],
        repo_dir => '' );
    my $plan    = $resolver->plan('mylib@^2.0');
    my $builder = Xeno::Build->new( store => $store, fetcher => $fetcher, jobs => 2 );
    my $res     = $builder->build_plan($plan);
    is scalar( $res->{roots}->@* ), 1, '1 root receipt returned';
    my $mylib_r = $res->{roots}[0];
    isa_ok $mylib_r, 'Xeno::Receipt';
    is $mylib_r->version, '2.1.0', 'built mylib 2.1.0';
    ok -f File::Spec->catfile( $mylib_r->prefix, 'include', 'mylib.h' ), 'DESTDIR usr/local un-nested cleanly';
    is [ $mylib_r->libs ], ['mylib'], 'scan_stage discovered mylib stem';
    ok scalar( $mylib_r->static_libs ) == 1, 'scan_stage discovered static archive';

    # jsonpkg stored as 'noarch' and unpinned; mylib pinned in .roots/
    my @roots = $store->list_roots;
    is scalar(@roots),  1,       'only root mylib pinned';
    is $roots[0]{name}, 'mylib', 'mylib pinned';

    # Second plan reuses store (0 builds)
    my $plan2 = $resolver->plan('mylib@^2.0');
    is $plan2->{nodes}{ $plan2->{roots}[0] }{action}, 'reuse_store', 'subsequent plan hits store';
};
subtest 'Failing test_hook prevents store promotion' => sub {
    my $tmp        = tempdir( CLEANUP => 1 );
    my $recipe_dir = File::Spec->catdir( $tmp, 'recipes' );
    my $store_dir  = File::Spec->catdir( $tmp, 'store' );
    ensure_dir($recipe_dir);
    write_text( File::Spec->catfile( $recipe_dir, 'badpkg.pl' ), <<~'END' );
        name 'badpkg';
        add_version '1.0.0' => {};
        on_install sub ($ctx) {
            Xeno::Util::write_bytes( File::Spec::Functions::catfile( $ctx->stage_dir, 'out.bin' ), 'bad' );
        };
        on_test sub ($ctx) {
            die "self-test exploded\n";
        };
        END
    my $abi   = Xeno::ABI->host_abi;
    my $store = Xeno::Store->new( root_dir => $store_dir );
    my $res   = Xeno::Resolver->new( store => $store, target_abi => $abi, host_abi => $abi, no_system => true, recipe_dirs => [$recipe_dir],
        repo_dir => '' );
    my $b = Xeno::Build->new( store => $store );
    like dies { $b->build_plan( $res->plan('badpkg') ) }, qr/self-test exploded/, 'failing test hook dies';
    is scalar( $store->list_installed('badpkg') ), 0, 'failed package was NOT promoted into store';
};
subtest 'All built-in drivers (cmake, meson, autotools, make, cargo, zig, archive) via mocked cmd_runner' => sub {
    my $tmp   = tempdir( CLEANUP => 1 );
    my $store = Xeno::Store->new( root_dir => File::Spec->catdir( $tmp, 'store' ) );
    my @calls;
    my $builder = Xeno::Build->new(
        store      => $store,
        jobs       => 6,
        cmd_runner => sub ( $cmd, %opts ) {
            push @calls, { cmd => $cmd, cwd => $opts{cwd}, env => $opts{env} };
            return true;
        }
    );
    my $host   = Xeno::ABI->parse('linux-x64-gnu');
    my $arm    = Xeno::ABI->parse( 'linux-a64-gnu', sysroot => '/opt/arm-sysroot' );
    my $tool_r = Xeno::Receipt->new( name => 'cmake', version => '3.29.0', kind => 'binary', bin_dirs => ['/opt/tools/bin'] );
    my $dep_r  = Xeno::Receipt->new(
        name              => 'zlib',
        version           => '1.3.1',
        include_dirs      => ['/opt/zlib/inc'],
        pkgconfig_dirs    => ['/opt/zlib/pc'],
        cmake_prefix_dirs => ['/opt/zlib']
    );
    my $make_ctx = sub ( $abi, $static = false ) {
        my $use_abi = $static ? $abi->with( linkage => 'static' ) : $abi;
        my $w       = $store->prepare_work( 'a' x 64 );
        my $env     = $builder->build_environment( $use_abi, [$dep_r], [$tool_r] );
        return Xeno::Build::Context->new(
            abi        => $use_abi,
            host_abi   => $host,
            name       => 'demo',
            version    => '1.0.0',
            src_dir    => $w->{src},
            build_dir  => $w->{bld},
            stage_dir  => $w->{stage},
            env        => $env,
            jobs       => 6,
            cmd_runner => sub ( $cmd, %opts ) {
                push @calls, { cmd => $cmd, cwd => $opts{cwd}, env => $opts{env} };
                return true;
            }
        );
    };

    # CMake cross-build
    @calls = ();
    my $cctx = $make_ctx->($arm);
    $builder->run_driver( 'cmake', $cctx, ['-DFOO=ON'] );
    is scalar(@calls), 3, 'cmake executes configure, build, install';
    ok( ( grep { $_ eq '-DCMAKE_SYSTEM_NAME=Linux' } $calls[0]{cmd}->@* ),        'cmake sets cross CMAKE_SYSTEM_NAME' );
    ok( ( grep { $_ eq '-DCMAKE_SYSROOT=/opt/arm-sysroot' } $calls[0]{cmd}->@* ), 'cmake sets CMAKE_SYSROOT' );
    ok( ( grep { $_ eq '-DFOO=ON' } $calls[0]{cmd}->@* ),                         'cmake forwards driver_args' );
    like $calls[0]{env}{PATH},            qr[\Q/opt/tools/bin\E], 'tool bin_dir injected into PATH';
    like $calls[0]{env}{PKG_CONFIG_PATH}, qr[\Q/opt/zlib/pc\E],   'dep pkgconfig_dir injected';

    # Meson static
    @calls = ();
    $builder->run_driver( 'meson', $make_ctx->( $host, true ) );
    is scalar(@calls), 3, 'meson executes setup, compile, install';
    ok( ( grep { $_ eq '--default-library=static' } $calls[0]{cmd}->@* ), 'meson sets static library mode' );

    # Autotools cross
    @calls = ();
    $builder->run_driver( 'autotools', $make_ctx->($arm) );
    is scalar(@calls), 3, 'autotools executes configure, make, make install';
    ok( ( grep { $_ eq '--host=aarch64-pc-linux-gnu' } $calls[0]{cmd}->@* ), 'autotools sets --host triple' );

    # Make, Cargo, Zig
    @calls = ();
    $builder->run_driver( 'make', $make_ctx->($host) );
    like $calls[0]{cmd}[0], qr[make], 'make driver ran';
    #
    @calls = ();
    $builder->run_driver( 'cargo', $make_ctx->($host) );
    like $calls[0]{cmd}[0], qr[cargo], 'cargo driver ran';
    #
    @calls = ();
    $builder->run_driver( 'zig', $make_ctx->($host) );
    is $calls[0]{cmd}[0], 'zig', 'zig driver ran';

    # Archive driver with explicit files mapping
    my $actx = $make_ctx->($host);
    write_bytes( File::Spec->catfile( $actx->src_dir, 'tool.bin' ), 'ELF' );
    $builder->run_driver( 'archive', $actx, { files => { 'tool.bin' => 'bin/mytool' } } );
    is read_bytes( File::Spec->catfile( $actx->stage_dir, 'bin', 'mytool' ) ), 'ELF', 'archive driver mapped file cleanly';
};
subtest 'Build context reflects the source actually acquired from a fallback chain' => sub {
    my $tmp        = tempdir( CLEANUP => 1 );
    my $recipe_dir = File::Spec->catdir( $tmp, 'recipes' );
    my $store_dir  = File::Spec->catdir( $tmp, 'store' );
    my $src_cache  = File::Spec->catdir( $tmp, 'src_archives' );
    ensure_dir($recipe_dir);
    ensure_dir($src_cache);
    #
    my $tgz = File::Spec->catfile( $src_cache, 'fallback-1.0.0.tar.gz' );
    my $tar = Archive::Tar->new;
    $tar->add_data( 'fallback-1.0.0/include/fallback.h', "#pragma once\n" );
    $tar->write( $tgz, Archive::Tar::COMPRESS_GZIP() );
    my $sha = sha256_hex( read_bytes($tgz) );
    ( my $uri = File::Spec->rel2abs($tgz) ) =~ s{\\}{/}g;
    $uri = $uri =~ m{\A/} ? "file://$uri" : "file:///$uri";
    #
    write_text( File::Spec->catfile( $recipe_dir, 'fallback.pl' ), <<~"END" );
        use File::Spec::Functions ();
        name 'fallback';
        kind 'header_only';
        add_version '1.0.0' => [
            { url => 'file:///no/such/fallback-mirror.tar.gz', sha256 => '0000000000000000000000000000000000000000000000000000000000000000', strip_components => 0 },
            { url => '$uri', sha256 => '$sha', strip_components => 1, driver => 'header_only' }
        ];
        on_install sub (\$ctx) {
            die "wrong driver: " . ( \$ctx->driver // 'undef' ) . "\\n" unless ( \$ctx->driver // '' ) eq 'header_only';
            die "wrong source\\n" unless ( \$ctx->source->{driver} // '' ) eq 'header_only';
            my \$inc = File::Spec::Functions::catdir( \$ctx->stage_dir, 'include' );
            Xeno::Util::ensure_dir(\$inc);
            Xeno::Util::write_text( File::Spec::Functions::catfile( \$inc, 'fallback.h' ), "#pragma once\\n" );
        };
        END
    #
    my $abi      = Xeno::ABI->host_abi;
    my $store    = Xeno::Store->new( root_dir     => $store_dir );
    my $fetcher  = Xeno::Fetch->new( download_dir => File::Spec->catdir( $tmp, 'dl' ), offline => true );
    my $resolver = Xeno::Resolver->new( store => $store, target_abi => $abi, host_abi => $abi, no_system => true, recipe_dirs => [$recipe_dir],
        repo_dir => '' );
    my $builder = Xeno::Build->new( store => $store, fetcher => $fetcher, jobs => 1 );
    my $res     = $builder->build_plan( $resolver->plan('fallback') );
    my $receipt = $res->{roots}[0];
    is $receipt->name, 'fallback', 'fallback package built';
    ok -f File::Spec->catfile( $receipt->prefix, 'include', 'fallback.h' ), 'fallback source was extracted and built';
};
#
done_testing;
