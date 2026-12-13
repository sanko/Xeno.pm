#!/usr/bin/env perl
use v5.40;
use File::Basename qw[basename];
use File::Spec     ();
use Test2::V1 -ipP;
use blib;
use Xeno::ABI;
use Xeno::Recipe;
#
my $recipes_dir  = File::Spec->catdir( File::Spec->curdir, 'recipes' );
my @recipe_files = sort glob( File::Spec->catfile( $recipes_dir, '*', '*.pl' ) );
#
is scalar(@recipe_files), 9, 'all shipped recipes are present';
#
my @expected = sort qw[cmake curl fmt libpng libsdl3 ninja openssl sqlite3 zlib];
my @actual   = sort map { my $n = basename($_); $n =~ s/\.pl\z//; $n } @recipe_files;
is \@actual, \@expected, 'recipe set matches the expected starter collection';
#
my @targets = map { Xeno::ABI->parse($_) } qw[linux-x64-gnu windows-x64-msvc macosx-a64];
for my $file (@recipe_files) {
    my ($base) = basename($file) =~ /\A(.+)\.pl\z/;
    my $recipe = eval { Xeno::Recipe->load_file($file) };
    if ( !$recipe ) {
        fail("failed to load $file: $@");
        next;
    }
    is $recipe->name, $base, "$base: recipe name matches file name";
    cmp_ok scalar( $recipe->available_versions ), '>', 0, "$base: declares at least one version";
    for my $abi (@targets) {
        my $eval = eval { $recipe->evaluate($abi) };
        if ( !$eval ) {
            fail( "$base: evaluate failed for " . $abi->os . '-' . $abi->arch . ": $@" );
            next;
        }
        ok defined $eval->{version},           "$base: resolves a version on " . $abi->os . '-' . $abi->arch;
        ok scalar( $eval->{sources}->@* ) > 0, "$base: resolves a source on " . $abi->os . '-' . $abi->arch;
    }
}
#
subtest 'cmake binary releases and source fallback' => sub {
    my $recipe = Xeno::Recipe->load_file( File::Spec->catfile( $recipes_dir, 'c', 'cmake.pl' ) );
    my $linux  = $recipe->evaluate( Xeno::ABI->parse('linux-x64-gnu') );
    like $linux->{sources}[0]{url}, qr{cmake-4\.5\.1-linux-x86_64\.tar\.gz\z}, 'linux binary asset selected';
    is $linux->{sources}[0]{strip_components}, 1, 'binary archive strips top-level directory';
    is scalar( $linux->{requires_tool}->@* ),  0, 'binary install needs no build tool';
    my $solaris = $recipe->evaluate( Xeno::ABI->parse('freebsd-x64') );
    is $solaris->{sources}[0]{driver},          'custom', 'freebsd platform falls back to source build';
    is scalar( $solaris->{requires_tool}->@* ), 1,        'source fallback requires make';
    is "$solaris->{requires_tool}[0]",          'make',   'make is the required tool';
    my $mac = $recipe->evaluate( Xeno::ABI->parse('macosx-a64') );
    is $mac->{sources}[0]{subdir}, 'CMake.app/Contents', 'macOS bundle payload relocation recorded';
};
subtest 'ninja bare executables use zero stripping' => sub {
    my $recipe = Xeno::Recipe->load_file( File::Spec->catfile( $recipes_dir, 'n', 'ninja.pl' ) );
    my $linux  = $recipe->evaluate( Xeno::ABI->parse('linux-x64-gnu') );
    like $linux->{sources}[0]{url}, qr{ninja-linux\.zip\z}, 'linux ninja zip selected';
    is $linux->{sources}[0]{strip_components}, 0, 'bare executable archive is not stripped';
    is scalar( $linux->{requires_tool}->@* ),  0, 'prebuilt ninja needs no cmake';
    my $solaris = $recipe->evaluate( Xeno::ABI->parse('freebsd-x64') );
    is $solaris->{sources}[0]{driver},          'cmake', 'source fallback builds with cmake';
    is scalar( $solaris->{requires_tool}->@* ), 1,       'source fallback requires cmake';
};
subtest 'fmt per-version driver and cmake arguments' => sub {
    my $recipe = Xeno::Recipe->load_file( File::Spec->catfile( $recipes_dir, 'f', 'fmt.pl' ) );
    my $abi    = Xeno::ABI->parse('linux-x64-gnu');
    my $shared = $recipe->evaluate( $abi, options => { header_only => 0 } );
    is $shared->{sources}[0]{driver},          'cmake',                               'compiled build selects the cmake driver';
    is $shared->{sources}[0]{cmake_args},      [ '-DFMT_DOC=OFF', '-DFMT_TEST=OFF' ], 'cmake args are attached to the source';
    is scalar( $shared->{requires_tool}->@* ), 1,                                     'compiled build requires cmake';
    my $header = $recipe->evaluate( $abi, options => { header_only => 1 } );
    is $header->{sources}[0]{driver},          'header_only', 'header-only build selects the header_only driver';
    is scalar( $header->{requires_tool}->@* ), 0,             'header-only build does not require cmake';
};
subtest 'dependency-heavy recipes evaluate cleanly' => sub {
    my $linux = Xeno::ABI->parse('linux-x64-gnu');
    for my $name (qw[curl libpng zlib libsdl3 openssl sqlite3]) {
        my $recipe = Xeno::Recipe->load_file( File::Spec->catfile( $recipes_dir, substr( $name, 0, 1 ), "$name.pl" ) );
        my $eval   = eval { $recipe->evaluate($linux) };
        ok $eval, "$name evaluates on linux";
        next unless $eval;
        cmp_ok scalar( $eval->{sources}->@* ), '>=', 1, "$name has at least one source";
    }
};
#
done_testing;
