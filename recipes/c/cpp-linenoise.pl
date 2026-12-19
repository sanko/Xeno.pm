use v5.40;
use File::Copy qw(copy);
use File::Path qw(make_path);
use File::Spec ();
use Xeno::Recipe;
name 'cpp-linenoise';
kind 'library';
homepage 'https://github.com/yhirose/cpp-linenoise';
description 'A single file multi-platform (Unix, Windows) C++ header-only linenoise-based readline library.';
license 'BSD-2-Clause';

# TODO: xmake declares kind library,headeronly.
add_urls 'https://github.com/yhirose/cpp-linenoise.git';
add_version '2021.11.05' => '4cd89adfbc07cedada1aa32be12991828919d91b';
on_install sub ($ctx) {
    my $inc = File::Spec->catdir( $ctx->stage_dir, 'include' );
    make_path($inc);
    copy( File::Spec->catfile( $ctx->src_dir, 'linenoise.hpp' ), File::Spec->catfile( $inc, 'linenoise.hpp' ) ) or
        die "copy linenoise.hpp failed: $!";
};
on_test sub ($ctx) {
    $ctx->check_cxxsnippets(
        <<'CPP',
#include <linenoise.hpp>
void test() { linenoise::SetMultiLine(true); }
CPP
        cxxflags => [ '-I' . File::Spec->catdir( $ctx->stage_dir, 'include' ) ]
    );
};
