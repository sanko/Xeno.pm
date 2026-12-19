use v5.40;
use File::Copy qw(copy);
use File::Path qw(make_path);
use File::Spec ();
use Xeno::Recipe;
name 'base64-terrakuh';
kind 'library';
homepage 'https://terrakuh.github.io/base64/classbase64.html';
description 'Simple, open source, header-only base64 encoder';
license 'Unlicense';

# TODO: xmake declares kind library,headeronly.
add_urls 'https://github.com/terrakuh/base64/archive/refs/tags/$(version).tar.gz', 'https://github.com/terrakuh/base64.git';
add_version 'v1.0' => '91bb16e7fc4571d6967bf85dc1c3c29679eade52c91b5d022f26f346ac8b592d';
on_install sub ($ctx) {
    my $inc = File::Spec->catdir( $ctx->stage_dir, 'include' );
    make_path($inc);
    copy( File::Spec->catfile( $ctx->src_dir, 'base64.hpp' ), File::Spec->catfile( $inc, 'base64.hpp' ) ) or die "copy base64.hpp failed: $!";
};
on_test sub ($ctx) {
    $ctx->check_cxxsnippets(
        <<'CPP',
#include <base64.hpp>
#include <string>
void test() {
    std::string encoded = base64::encode("hello, world");
    (void)encoded;
}
CPP
        cxxflags => [ '-std=c++11', '-I' . File::Spec->catdir( $ctx->stage_dir, 'include' ) ]
    );
};
