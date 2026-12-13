use v5.40;
use File::Spec ();
use File::Temp qw[tempdir];
use Test2::V1 -ipP;
use blib;
use Xeno;
use Xeno::CLI;
use Xeno::Store;
use Xeno::Util qw[ensure_dir write_text write_bytes];
#
subtest 'help, version, providers, and unknown command' => sub {
    my $out = '';
    my $err = '';
    open my $out_fh, '>', \$out;
    open my $err_fh, '>', \$err;
    #
    my $cli = Xeno::CLI->new( stdout => $out_fh, stderr => $err_fh );
    #
    is $cli->run('--help'), 0, 'xeno --help exit 0';
    like $out, qr[Usage: xeno], 'help output printed';
    #
    $out = '';
    is $cli->run('-V'), 0, 'xeno -V exit 0';
    like $out, qr[Xeno v], 'version output printed';
    #
    $out = '';
    is( $cli->run('providers'), 0, 'xeno providers exit 0' );
    like( $out, qr/recipe\s+sandbox/, 'providers table printed' );
    #
    $err = '';
    is( $cli->run('nonexistent_command'), 2, 'unknown command exits 2' );
    like( $err, qr[Unknown command], 'unknown command error printed' );
};
subtest 'install, info, env, lock, remove, and gc' => sub {
    my $tmp        = tempdir( CLEANUP => 1 );
    my $recipe_dir = File::Spec->catdir( $tmp, 'recipes' );
    my $store_dir  = File::Spec->catdir( $tmp, 'store' );
    ensure_dir($recipe_dir);
    write_text( File::Spec->catfile( $recipe_dir, 'zlib.pl' ), <<~'END' );
        use File::Spec::Functions ();
        name 'zlib';
        version '1.3.1' => {};
        build sub ($ctx) {
            my $inc = File::Spec::Functions::catdir( $ctx->stage_dir, 'include' );
            my $lib = File::Spec::Functions::catdir( $ctx->stage_dir, 'lib' );
            Xeno::Util::ensure_dir($inc);
            Xeno::Util::ensure_dir($lib);
            Xeno::Util::write_text( File::Spec::Functions::catfile( $inc, 'zlib.h' ), "/* zlib */\n" );
            my $lname = $ctx->is_windows && !$ctx->is_mingw ? 'zlib.lib' : 'libz.a';
            Xeno::Util::write_bytes( File::Spec::Functions::catfile( $lib, $lname ), 'Z' );
        };
        END
    my $out = '';
    my $err = '';
    open my $out_fh, '>', \$out;
    open my $err_fh, '>', \$err;
    #
    my $xeno = Xeno->new(
        store       => Xeno::Store->new( root_dir => $store_dir ),
        target_abi  => Xeno::ABI->host_abi,
        host_abi    => Xeno::ABI->host_abi,
        no_system   => true,
        recipe_dirs => [$recipe_dir],
        repo_dir    => ''
    );
    #
    my $cli = Xeno::CLI->new( stdout => $out_fh, stderr => $err_fh, xeno => $xeno );

    # install --dry-run
    $out = '';
    is( $cli->run( 'install', '--dry-run', 'zlib@^1.3' ), 0, 'install --dry-run exit 0' );
    like( $out, qr/Plan for target ABI:/, 'dry-run printed plan' );
    like( $out, qr/build\s+zlib/,         'zlib marked for build' );

    # real install
    $out = '';
    is( $cli->run( 'install', 'zlib@^1.3' ), 0, 'xeno install exit 0' );
    like( $out, qr/Installed zlib\@1\.3\.1/, 'install confirmation printed' );

    # info projections
    $out = '';
    is( $cli->run( 'info', '--cflags', 'zlib' ), 0, 'info --cflags exit 0' );
    like( $out, qr/-I.*include/, 'cflags printed' );
    $out = '';
    is( $cli->run( 'info', '--prefix', 'zlib' ), 0, 'info --prefix exit 0' );
    like( $out, qr/\Q$store_dir\E/, 'prefix printed' );
    $out = '';
    is( $cli->run( 'info', '--json', 'zlib' ), 0, 'info --json exit 0' );
    like( $out, qr/"name"\s*:\s*"zlib"/, 'json receipt printed' );
    #
    $out = '';
    is( $cli->run( 'env', '--json', 'zlib' ), 0, 'env --json exit 0' );
    like( $out, qr/"PATH"/, 'env JSON printed' );
    #
    my $lock_file = File::Spec->catfile( $tmp, 'test.lock' );
    $out = '';
    is( $cli->run( 'lock', '--file', $lock_file, 'zlib' ), 0, 'lock exit 0' );
    ok( -f $lock_file, 'lockfile created' );
    #
    $out = '';
    is( $cli->run( 'gc', '--dry-run' ), 0, 'gc --dry-run exit 0' );
    like( $out, qr/\[dry-run\] Would prune/, 'gc dry-run summary printed' );
    #
    $out = '';
    is( $cli->run( 'remove', '--gc', 'zlib' ), 0, 'remove --gc exit 0' );
    like( $out, qr/Unpinned roots:\s+- zlib/, 'root unpinned' );
};
#
done_testing;
