use v5.40;
use File::Spec ();
use File::Temp qw[tempdir];
use Test2::V1 -ipP;
use blib;
use Xeno;
use Xeno::ABI;
use Xeno::CLI;
use Xeno::Repo;
use Xeno::Store;
use Xeno::Util qw[ensure_dir write_text];
#
binmode STDOUT;
binmode STDERR;
my $tmp        = tempdir( CLEANUP => 1 );
my $recipe_dir = File::Spec->catdir( $tmp, 'recipes' );
my $cache_dir  = File::Spec->catdir( $tmp, 'cache' );
ensure_dir( File::Spec->catdir( $recipe_dir, 'z' ) );
write_text( File::Spec->catfile( $recipe_dir, 'z', 'zlib.pl' ), <<~'END' );
        use File::Spec::Functions ();
        name 'zlib';
        description 'zlib compression library';
        version '1.3.1' => {};
        build sub ($ctx) {
            my $inc = File::Spec::Functions::catdir( $ctx->stage_dir, 'include' );
            my $lib = File::Spec::Functions::catdir( $ctx->stage_dir, 'lib' );
            Xeno::Util::ensure_dir($inc);
            Xeno::Util::ensure_dir($lib);
            Xeno::Util::write_text( File::Spec::Functions::catfile( $inc, 'zlib.h' ), "/* zlib */\n" );
            my $lname = $ctx->is_windows && !$ctx->is_mingw ? 'zlib.lib' : 'libz.a';
            Xeno::Util::write_bytes( File::Spec::Functions::catfile( $lib, $lname ), 'Z' );
        }
        END
local $ENV{XENO_CACHE} = $cache_dir;
my $repo  = Xeno::Repo->new( cache_dir => $cache_dir, local_dirs => [$recipe_dir], repos => [], offline => 1 );
my $store = Xeno::Store->new( root_dir => File::Spec->catdir( $tmp, 'store' ) );
my $xeno  = Xeno->new(
    store       => $store,
    target_abi  => Xeno::ABI->host_abi,
    host_abi    => Xeno::ABI->host_abi,
    no_system   => true,
    recipe_dirs => [$recipe_dir],
    repo_dir    => '',
    repo        => $repo
);
my $out = '';
my $err = '';
open my $out_fh, '>', \$out;
open my $err_fh, '>', \$err;
my $cli = Xeno::CLI->new( stdout => $out_fh, stderr => $err_fh, xeno => $xeno );
sub reset_out { seek( $out_fh, 0, 0 ); truncate( $out_fh, 0 ); $out = '' }
#
subtest 'search and list output' => sub {
    reset_out();
    is( $cli->run( 'search', 'zlib' ), 0, 'search exit 0' );
    like $out, qr[-> zlib-(.+): (.+)$]m, 'search prints name, version, description';
    reset_out();
    is $cli->run( 'search', '--json', 'z*' ), 0, 'search --json exit 0';
    like $out, qr["query"\s*:\s*"z\*"], 'search JSON includes query';
    like $out, qr["name"\s*:\s*"zlib"], 'search JSON includes result';
    reset_out();
    is $cli->run( 'search', 'definitely-not-a-package' ), 0, 'empty search exit 0';
    like $out, qr[No packages found], 'empty search message printed';
};
subtest 'install, list, scan, and depgraph' => sub {
    reset_out();
    is $cli->run( 'install', 'zlib' ), 0, 'install exit 0';
    reset_out();
    is $cli->run('list'), 0, 'list exit 0';
    diag $out;
    like $out, qr[zlib\s+1\.3\.1\s+\S+\s+[0-9a-f]{8}], 'list prints package, version, abi, short digest';
    reset_out();
    is $cli->run( 'list', '--json' ), 0, 'list --json exit 0';
    diag $out;
    like $out, qr["name"\s*:\s*"zlib"], 'list JSON includes receipt';
    reset_out();
    is $cli->run('scan'), 0, 'scan exit 0';
    like $out,   qr[zlib-1\.3\.1:], 'scan prints package header';
    unlike $out, qr[broken],        'healthy scan has no broken marker';
    reset_out();
    is $cli->run( 'scan', '--json' ), 0, 'scan --json exit 0';
    like $out, qr["status"\s*:\s*"ok"], 'scan JSON reports ok';
    reset_out();
    is $cli->run( 'info', '--depgraph', 'zlib' ), 0, 'info --depgraph exit 0';
    like $out, qr[zlib\@1\.3\.1], 'plain depgraph lists root';
    reset_out();
    is $cli->run( 'info', '--depgraph', '--format', 'dot', 'zlib' ), 0, 'info depgraph dot exit 0';
    like $out, qr[^digraph xeno_deps], 'dot depgraph header';
    like $out, qr["zlib\@1\.3\.1"],    'dot depgraph node';
    reset_out();
    is $cli->run( 'info', '--depgraph', '--format', 'json', 'zlib' ), 0, 'info depgraph json exit 0';
    like $out, qr["roots"], 'json depgraph includes roots';
    like $out, qr["nodes"], 'json depgraph includes nodes';
};
subtest 'test forces a rebuild' => sub {
    reset_out();
    is $cli->run( 'test', 'zlib' ), 0, 'test exit 0';
    like $out, qr[\[ok\] zlib\@1\.3\.1 tested], 'test confirmation printed';
};
subtest 'export and import via CLI' => sub {
    my $bundle = File::Spec->catfile( $tmp, 'zlib-bundle.tar.gz' );
    reset_out();
    is( $cli->run( 'export', '-o', $bundle, 'zlib' ), 0, 'export exit 0' );
    like( $out, qr/Exported zlib to/, 'export confirmation printed' );
    ok( -f $bundle, 'bundle created' );
    my $store2 = Xeno::Store->new( root_dir => File::Spec->catdir( $tmp, 'store2' ) );
    my $xeno2  = Xeno->new(
        store       => $store2,
        target_abi  => Xeno::ABI->host_abi,
        host_abi    => Xeno::ABI->host_abi,
        no_system   => true,
        recipe_dirs => [$recipe_dir],
        repo_dir    => '',
        repo        => $repo
    );
    my $cli2 = Xeno::CLI->new( stdout => $out_fh, stderr => $err_fh, xeno => $xeno2 );
    reset_out();
    is( $cli2->run( 'import', '-i', $bundle ), 0, 'import exit 0' );
    like( $out, qr/Imported zlib\@1\.3\.1/, 'import confirmation printed' );
    reset_out();
    is( $cli2->run('list'), 0, 'list after import exit 0' );
    like( $out, qr/zlib\s+1\.3\.1/, 'imported package listed' );
};
subtest 'clean and repo management' => sub {
    my $downloads = File::Spec->catdir( $cache_dir, 'downloads', 'nested' );
    ensure_dir($downloads);
    write_text( File::Spec->catfile( $downloads, 'x.bin' ), 'x' x 64 );
    reset_out();
    is( $cli->run( 'clean', '--cache' ), 0, 'clean --cache exit 0' );
    like( $out, qr/Removed \d+ cache director/, 'clean reports removed cache dirs' );
    ok( !-d File::Spec->catdir( $cache_dir, 'downloads' ), 'downloads cache removed' );
    reset_out();
    is( $cli->run( 'repo', 'add', 'extra', 'https://example.invalid/extra.git' ), 0, 'repo add exit 0' );
    like( $out, qr/Added repository 'extra'/, 'repo add confirmation' );
    reset_out();
    is( $cli->run( 'repo', 'list' ), 0, 'repo list exit 0' );
    like( $out, qr/extra\s+https:\/\/example\.invalid\/extra\.git/, 'repo list shows added repo' );
    reset_out();
    is( $cli->run( 'add-repo', 'flat', 'https://example.invalid/flat.git' ), 0, 'add-repo alias exit 0' );
    reset_out();
    is( $cli->run('list-repo'), 0, 'list-repo alias exit 0' );
    like( $out, qr/flat\s+https:\/\/example\.invalid\/flat\.git/, 'list-repo alias shows repo' );
    reset_out();
    is( $cli->run( 'rm-repo', 'flat' ), 0, 'rm-repo alias exit 0' );
    like( $out, qr/Removed repository 'flat'/, 'rm-repo confirmation' );
    reset_out();
    is( $cli->run( 'repo', 'remove', '--all' ), 0, 'repo remove --all exit 0' );
    like( $out, qr/Removed all repositories/, 'remove all confirmation' );
};
subtest 'help advertises new commands' => sub {
    reset_out();
    is( $cli->run('--help'), 0, 'help exit 0' );
    for my $cmd (qw[search scan list download export import clean test repo]) {
        like( $out, qr/^\s+\Q$cmd\E\s/m, "help lists $cmd" );
    }
};
#
done_testing;
