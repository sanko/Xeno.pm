use v5.40;
use File::Copy qw(copy);
use File::Path qw(make_path);
use File::Spec ();
use Xeno::Recipe;
name 'argy';
kind 'library';
homepage 'https://github.com/mshenoda/argy';
description 'A lightweight, header-only command-line argument parsing library for C++17';
license 'MIT';

# TODO: xmake declares kind library,headeronly.
add_urls 'https://github.com/mshenoda/argy/archive/refs/tags/$(version).tar.gz', 'https://github.com/mshenoda/argy.git';
add_version 'v0.6.0' => 'a2d18d046234a0f12fa7508ffeb4f897108fb82238b36c14fbc6b51a2b7265e9';
on_install sub ($ctx) {
    my $inc = File::Spec->catdir( $ctx->stage_dir, 'include' );
    make_path($inc);
    copy( File::Spec->catfile( $ctx->src_dir, 'include', 'argy.hpp' ), File::Spec->catfile( $inc, 'argy.hpp' ) ) or die "copy argy.hpp failed: $!";
};
on_test sub ($ctx) {
    $ctx->check_cxxsnippets(
        <<'CPP',
#include <argy.hpp>
void test() {
    Argy::CliParser cli(0, nullptr);
}
CPP
        cxxflags => [ '-std=c++17', '-I' . File::Spec->catdir( $ctx->stage_dir, 'include' ) ]
    );
};
