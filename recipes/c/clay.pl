use v5.40;
use File::Copy qw(copy);
use File::Path qw(make_path);
use File::Spec ();
use Xeno::Recipe;
use Xeno::Util ();
name 'clay';
kind 'library';
homepage 'https://nicbarker.com/clay';
description 'High performance UI layout library in C.';
license 'zlib';

# TODO: xmake declares kind library,headeronly.
add_urls 'https://github.com/nicbarker/clay/archive/refs/tags/$(version).tar.gz', 'https://github.com/nicbarker/clay.git';
add_version 'v0.14' => 'ee8f6477020dd72afe8cf6f8d3ab6855980028289a2b677a1423d17aab983585';
add_version 'v0.13' => 'c4b0e765e1b60cdcbdf25bf2f76a914f9f5dbee40900c261d691ce3fa46d3870';
add_version 'v0.12' => 'b36f19352635edeb6d770fe77fab267982d9f206beb541849578de9f0aaff825';
add_configs renderer => { type => 'bool', default => true, description => 'Enable renderer headers/examples' };
on_install sub ($ctx) {
    my $inc = File::Spec->catdir( $ctx->stage_dir, 'include' );
    make_path($inc);
    copy( File::Spec->catfile( $ctx->src_dir, 'clay.h' ), File::Spec->catfile( $inc, 'clay.h' ) ) or die "copy clay.h failed: $!";
    Xeno::Util::copy_tree( File::Spec->catdir( $ctx->src_dir, 'renderers' ), File::Spec->catdir( $inc, 'renderers' ) )
        if $ctx->option('renderer') && -d File::Spec->catdir( $ctx->src_dir, 'renderers' );
};
on_test sub ($ctx) {
    $ctx->check_csnippets(
        <<'C',
#define CLAY_IMPLEMENTATION
#include <clay.h>
void test(void) { Clay_MinMemorySize(); }
C
        cflags => [ '-I' . File::Spec->catdir( $ctx->stage_dir, 'include' ) ]
    );
};
