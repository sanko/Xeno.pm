use v5.40;
use Digest::SHA qw[sha256_hex];
use File::Spec  ();
use File::Temp  qw[tempdir];
use Test2::V1 -ipP;
use blib;
use Xeno::ABI;
use Xeno::Recipe;
use Xeno::Util qw[ensure_dir write_text];
#
subtest 'Sharding, repository lookup, and dist:: isolation' => sub {
    is Xeno::Recipe->shard_for('zlib'),    'z', 'letter shard';
    is Xeno::Recipe->shard_for('7zip'),    '7', 'digit shard';
    is Xeno::Recipe->shard_for('_custom'), '_', 'punctuation shard';
    like dies { Xeno::Recipe->shard_for('../evil') }, qr[Unsafe], 'path traversal rejected';
    my $tmp      = tempdir( CLEANUP => 1 );
    my $dist_dir = File::Spec->catdir( $tmp, 'mydist' );
    my $repo_dir = File::Spec->catdir( $tmp, 'repo' );
    my $ov_dir   = File::Spec->catdir( $tmp, 'override' );
    ensure_dir File::Spec->catdir( $dist_dir, 'recipes', 'z' );
    ensure_dir File::Spec->catdir( $repo_dir, 'recipes', 'z' );
    ensure_dir $ov_dir;
    my $dist_z = File::Spec->catfile( $dist_dir, 'recipes', 'z', 'zlib.pl' );
    my $repo_z = File::Spec->catfile( $repo_dir, 'recipes', 'z', 'zlib.pl' );
    my $repo_c = File::Spec->catfile( $repo_dir, 'recipes', 'c', 'curl.pl' );
    my $ov_z   = File::Spec->catfile( $ov_dir, 'zlib.pl' );
    write_text $dist_z, "name 'zlib';\n";
    write_text $repo_z, "name 'zlib';\n";
    ensure_dir File::Spec->catdir( $repo_dir, 'recipes', 'c' );
    write_text $repo_c, "name 'curl';\n";
    write_text $ov_z,   "name 'zlib';\n";
    is Xeno::Recipe->find_recipe( 'zlib', recipe_dirs => [$ov_dir], repo_dir  => $repo_dir ),   $ov_z,   'local override takes precedence over repo';
    is Xeno::Recipe->find_recipe( 'curl', recipe_dirs => [$ov_dir], repo_dir  => $repo_dir ),   $repo_c, 'falls back to sharded repo';
    is Xeno::Recipe->find_recipe( 'zlib', dist        => true,      dist_dirs => [$dist_dir] ), $dist_z, 'dist => true resolves inside dist_dirs';
    is Xeno::Recipe->find_recipe( 'curl', dist        => true,      dist_dirs => [$dist_dir] ), U(), 'dist => true never falls back to external repo';
};
subtest 'Isolated DSL loading, GitHub sugar, options, and lazy evaluation' => sub {
    my $tmp   = tempdir( CLEANUP => 1 );
    my $rfile = File::Spec->catfile( $tmp, 'libsdl3.pl' );
    my $body  = <<~'END_RECIPE';
        name        'libsdl3';
        description 'Simple DirectMedia Layer';
        license     'zlib';
        github      'libsdl-org/SDL';
        driver      'cmake';

        add_configs shared  => { type => 'bool',     default => true };
        add_configs wayland => { type => 'tristate', default => 'auto' };
        add_configs backend => { type => 'enum',     values  => [qw/auto x11 wayland/], default => 'auto' };
        add_configs sdk_dir => { type => 'path',     default => undef };

        add_version '3.4.20' => [
            sub ($ctx) {
                return $ctx->is_plat('windows')
                    ? { github_release => 'SDL3-devel-3.4.20-VC.zip', release_tag => 'release-3.4.20', sha256 => 'winsha' }
                    : undef;
            },
            { github_archive => 'release-3.4.20', sha256 => 'srcsha', strip_components => 1 },
        ];
        add_version '3.2.0' => { github_archive => 'release-3.2.0', sha256 => 'oldsha' };

        add_tool_deps 'cmake@>=3.25';
        add_tool_deps 'ninja', when => { plat => 'windows' };
        add_deps 'wayland@>=1.20', when => sub ($ctx) {
            $ctx->is_plat('linux') && $ctx->option('wayland') ne 'off';
        };

        on_load sub ($ctx) {
            if ( $ctx->is_plat('macosx') ) {
                $ctx->add_frameworks('Cocoa', 'Metal');
            }
            if ( !$ctx->is_shared ) {
                $ctx->add_defines('SDL_STATIC');
            }
        };

        my $built = 0;
        on_install sub ($ctx) { $built++ };
        on_test sub ($ctx) { $built++ };
        END_RECIPE
    write_text( $rfile, $body );
    my $recipe = Xeno::Recipe->load_file($rfile);
    isa_ok $recipe, 'Xeno::Recipe';
    is $recipe->name,                   'libsdl3',                               'name parsed';
    is $recipe->recipe_hash,            sha256_hex($body),                       'recipe_hash matches SHA-256 of file';
    is $recipe->homepage,               'https://github.com/libsdl-org/SDL',     'github sugar defaulted homepage';
    is $recipe->git_url,                'https://github.com/libsdl-org/SDL.git', 'github sugar defaulted git_url';
    is [ $recipe->available_versions ], [ '3.4.20', '3.2.0' ],                   'versions recorded';

    # Unknown option / bad enum / bad bool fail fast
    like dies { $recipe->coerce_options( { bogus   => 1 } ) },          qr[Unknown option],  'unknown option rejected';
    like dies { $recipe->coerce_options( { backend => 'directfb' } ) }, qr[Invalid value],   'invalid enum rejected';
    like dies { $recipe->coerce_options( { shared  => 'maybe' } ) },    qr[Invalid boolean], 'invalid bool rejected';

    # Evaluate on Linux arm64 cross-target (from any host OS!)
    my $host_x64  = Xeno::ABI->parse('linux-x64-gnu');
    my $linux_a64 = Xeno::ABI->parse('linux-a64-gnu');
    my $lin_plan = $recipe->evaluate( $linux_a64, host_abi => $host_x64, constraint => '^3.2', options => { wayland => true, backend => 'wayland' } );
    is $lin_plan->{version},                   '3.4.20', 'selected highest matching version';
    is $lin_plan->{options}{wayland},          'on',     'tristate true coerced to on';
    is $lin_plan->{explicit_options}{wayland}, T(),      'explicit_options tracks user-provided keys';
    is $lin_plan->{explicit_options}{shared},  F(),      'default-filled options are not marked explicit';
    ok $lin_plan->{context}->is_cross, 'context detects cross-compilation cleanly';
    is [ map {"$_"} $lin_plan->{requires}->@* ],      ['wayland@>=1.20'], 'when callback matched linux + wayland';
    is [ map {"$_"} $lin_plan->{requires_tool}->@* ], ['cmake@>=3.25'],   'ninja skipped on non-windows';
    is $lin_plan->{sources},
        [ { url => 'https://github.com/libsdl-org/SDL/archive/refs/tags/release-3.4.20.tar.gz', sha256 => 'srcsha', strip_components => 1 } ],
        'linux skipped windows prebuilt and expanded github_archive';

    # Evaluate on Windows static target
    my $win_static = Xeno::ABI->parse('windows-x64-msvc-msvc-static');
    my $win_plan   = $recipe->evaluate( $win_static, options => { shared => 'no' } );
    is [ map {"$_"} $win_plan->{requires}->@* ],      [],                          'wayland skipped on windows';
    is [ map {"$_"} $win_plan->{requires_tool}->@* ], [ 'cmake@>=3.25', 'ninja' ], 'ninja included for windows';
    is $win_plan->{defines},                          ['SDL_STATIC'],              'on_load hook injected SDL_STATIC for static build';
    is $win_plan->{sources}[0]{url}, 'https://github.com/libsdl-org/SDL/releases/download/release-3.4.20/SDL3-devel-3.4.20-VC.zip',
        'windows resolved github_release candidate first';

    # Git ref version evaluation
    my $git_plan = $recipe->evaluate( $linux_a64, constraint => '#main' );
    is $git_plan->{sources}, [ { git_url => 'https://github.com/libsdl-org/SDL.git', ref => 'main' } ], '#ref resolves git_url';
};
#
done_testing;
