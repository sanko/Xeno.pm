#!/usr/bin/env perl
use v5.40;
use File::Spec ();
use File::Temp qw[tempdir];
use Test2::V1 -ipP;
use blib;
use Xeno::Repo;
use Xeno::Util qw[ensure_dir write_text];
#
sub write_recipe ( $dir, $shard, $name, $body ) {
    my $base = File::Spec->catdir( $dir, $shard );
    ensure_dir($base);
    write_text( File::Spec->catfile( $base, "$name.pl" ), $body );
}
#
subtest 'Local recipe discovery, list, search, and details' => sub {
    my $tmp = tempdir( CLEANUP => 1 );
    my $rd  = File::Spec->catdir( $tmp, 'recipes' );
    write_recipe( $rd, 'z', 'zlib',
        qq{name 'zlib';\ndescription 'zlib compression library';\nhomepage 'https://zlib.net';\n} .
            qq{version '1.2.13' => { url => 'https://e/z-1.2.13.tgz' };\n} .
            qq{version '1.3.1'  => { url => 'https://e/z-1.3.1.tgz' };\n} );
    write_recipe( $rd, 'f', 'fmt',     qq{name 'fmt';\ndescription 'formatting library';\nversion '10.2.1' => {};\n} );
    write_recipe( $rd, '',  'flatpkg', qq{name 'flatpkg';\nversion '0.1' => {};\n} );
    my $repo = Xeno::Repo->new( cache_dir => $tmp, local_dirs => [$rd], repos => [], offline => 1 );
    like $repo->find_recipe_file('zlib'), qr/\Q@{[ File::Spec->catfile( $rd, 'z' ) ]}\E/, 'sharded recipe found';
    my $flat = $repo->find_recipe_file('flatpkg');
    ok defined $flat, 'flat recipe found in local dir';
    is $repo->find_recipe_file('missing'), undef, 'missing recipe returns undef';
    is join( '|', $repo->list_names ),   'flatpkg|fmt|zlib', 'list_names discovers sharded and flat recipes';
    is join( '|', $repo->search('z*') ), 'zlib',             'wildcard search matches names';
    is join( '|', $repo->search('LI') ), 'zlib',             'substring search is case-insensitive';
    my @details = $repo->search_details('zlib');
    is scalar(@details),         1,                          'search_details returns one entry';
    is $details[0]{name},        'zlib',                     'details name';
    is $details[0]{version},     '1.3.1',                    'details latest stable version';
    is $details[0]{description}, 'zlib compression library', 'details description';
    is $details[0]{provider},    'recipe',                   'details provider';
};
subtest 'Repository registry save/load and removal' => sub {
    my $tmp  = tempdir( CLEANUP => 1 );
    my $repo = Xeno::Repo->new( cache_dir => $tmp, local_dirs => [], repos => [], offline => 1 );
    is scalar( $repo->list_repos ), 0, 'starts with no repositories';
    $repo->add_repo( name => 'beta',  url => 'https://example.invalid/beta.git' );
    $repo->add_repo( name => 'alpha', url => 'https://example.invalid/alpha.git', branch => 'dev' );
    $repo->add_repo( name => 'beta',  url => 'https://example.invalid/beta2.git' );
    my @repos = $repo->list_repos;
    is scalar(@repos),  2,                                   'duplicate name replaced';
    is $repos[1]{name}, 'beta',                              'replacement keeps position';
    is $repos[1]{url},  'https://example.invalid/beta2.git', 'replacement updates url';
    my $cfg = $repo->save_repos;
    ok -f $cfg, 'repos.json written';
    my $loaded = Xeno::Repo->new( cache_dir => $tmp, local_dirs => [], offline => 1 );
    is join( '|', map { $_->{name} } $loaded->list_repos ), 'alpha|beta', 'registry round-trips through repos.json';
    ok $loaded->remove_repo('alpha'),  'remove_repo reports success';
    ok !$loaded->remove_repo('alpha'), 'removing missing repo reports false';
    $loaded->save_repos;
    my $reloaded = Xeno::Repo->new( cache_dir => $tmp, local_dirs => [], offline => 1 );
    is join( '|', map { $_->{name} } $reloaded->list_repos ), 'beta', 'removal persisted';
};
subtest 'Raw HTTPS fallback uses configured raw_url and caches downloaded recipe' => sub {
    my $tmp       = tempdir( CLEANUP => 1 );
    my $body      = "name 'remote';\nversion '1.0' => {};\n";
    my $fake_http = bless { seen => [], body => $body }, 'FakeHTTP';
    {
        no warnings 'once';
        *FakeHTTP::get = sub ( $self, $url ) {
            push $self->{seen}->@*, $url;
            return { success => 1, status => 200, content => $self->{body} };
        };
    }
    my $repo = Xeno::Repo->new(
        cache_dir          => $tmp,
        local_dirs         => [],
        offline            => 0,
        http_client        => $fake_http,
        repos              => [ { name => 'r', raw_url => 'https://example.invalid/recipes/' } ],
        allow_raw_fallback => 1
    );
    my $path = $repo->find_recipe_file('remote');
    is $path,                 File::Spec->catfile( $tmp, 'raw', 'r', 'r', 'remote.pl' ), 'raw recipe cached under shard';
    is $fake_http->{seen}[0], 'https://example.invalid/recipes/r/remote.pl',             'raw URL built from raw_url and shard';
    ok -f $path, 'raw recipe written to disk';
};
#
done_testing;
