use v5.40;
use experimental qw[builtin];
use Test2::V0;
use File::Path qw[make_path remove_tree];
use File::Spec ();
use File::Temp qw[tempdir];
use lib 'lib';
use Xeno;
use Xeno::CLI;
use Xeno::Recipe;
use Xeno::Store;
use Xeno::Util ();
my $tmp   = tempdir( CLEANUP => 1 );
my $store = Xeno::Store->new( root_dir => File::Spec->catdir( $tmp, 'store' ) );
my $xeno  = Xeno->new( store => $store );
subtest 'xeno doctor human and json output' => sub {
    my $out = '';
    open my $ofh, '>', \$out or die $!;
    my $cli = Xeno::CLI->new( stdout => $ofh, xeno => $xeno );
    my $rc  = $cli->run( 'doctor', '--json' );
    is( $rc, 0, 'doctor --json exited with 0' );
    my $data = eval { Xeno::Util::decode_json( $out, utf8 => true ) };
    ok( ref($data) eq 'HASH' && ref( $data->{checks} ) eq 'ARRAY', 'doctor emitted valid JSON checks array' );
    my %checks = map { $_->{name} => $_->{status} } @{ $data->{checks} };
    is( $checks{'Perl Version'},   'ok', 'Perl Version check passed' );
    is( $checks{'Host ABI'},       'ok', 'Host ABI check passed' );
    is( $checks{'Store Location'}, 'ok', 'Store Location check passed' );
    $out = '';
    $rc  = $cli->run('doctor');
    is( $rc, 0, 'doctor human output exited with 0' );
    like( $out, qr/Xeno Doctor System Report/, 'doctor output contains header' );
    like( $out, qr/Store Location/,            'doctor output contains store check' );
};
subtest 'xeno new recipe template generation and loading' => sub {
    my $out = '';
    open my $ofh, '>', \$out or die $!;
    my $cli         = Xeno::CLI->new( stdout => $ofh, xeno => $xeno );
    my $recipe_dest = File::Spec->catfile( $tmp, 'recipes', 't', 'testpkg.pl' );
    my $rc          = $cli->run(
        'new',       'testpkg', '--github', 'example/testpkg',          '--version', '2.4.0',
        '--license', 'MIT',     '--desc',   'Test package description', '--out',     $recipe_dest
    );
    is( $rc, 0, 'xeno new exited 0' );
    ok( -f $recipe_dest, 'created recipe file at requested path' );
    my $recipe = eval { Xeno::Recipe->load_file($recipe_dest) };
    ok( defined $recipe, 'generated recipe is valid syntax and loads cleanly' );
    is( $recipe->name,                   'testpkg',         'recipe name matches' );
    is( $recipe->github,                 'example/testpkg', 'github repo matches' );
    is( $recipe->license,                'MIT',             'license matches' );
    is( [ $recipe->available_versions ], ['2.4.0'],         'declared version matches' );
    is( [ $recipe->declared_versions ],  ['2.4.0'],         'declared version matches' );

    # Refuse overwrite without --force (captured via stderr and exit code)
    my $err_buf = '';
    open my $efh, '>', \$err_buf or die $!;
    my $cli_test   = Xeno::CLI->new( stdout => $ofh, stderr => $efh, xeno => $xeno );
    my $rc_refused = $cli_test->run( 'new', 'testpkg', '--out', $recipe_dest );
    is( $rc_refused, 1, 'xeno new without --force returns exit code 1' );
    like( $err_buf, qr/already exists/i, 'refuses to overwrite without --force and prints error to stderr' );

    # Overwrite with --force
    my $rc_force = $cli->run( 'new', 'testpkg', '--out', $recipe_dest, '--version', '3.0.0', '--force' );
    is( $rc_force, 0, 'xeno new --force overwrites cleanly' );
    my $reloaded = Xeno::Recipe->load_file($recipe_dest);
    is( [ $reloaded->available_versions ], ['3.0.0'], 'reloaded recipe has new version' );
};
done_testing();
