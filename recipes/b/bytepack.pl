use v5.40;
use File::Spec ();
use Xeno::Recipe;
use Xeno::Util ();
name 'bytepack';
kind 'library';
homepage 'https://github.com/farukeryilmaz/bytepack';
description 'C++ Binary Serialization Made Easy: Header-only, configurable endianness, cross-platform, no IDL, no exceptions, and no macros';
license 'MIT';

# TODO: xmake declares kind library,headeronly.
# TODO: on_check enforces C++20 std::ranges support via check_cxxsnippets; Xeno has no on_check phase.
add_urls 'https://github.com/farukeryilmaz/bytepack/archive/refs/tags/$(version).tar.gz', 'https://github.com/farukeryilmaz/bytepack.git';
add_version 'v0.1.0' => '7761cf51736d4e1a65ca69323182930967846eaed04adddfd316f59a5c2eb244';
on_install sub ($ctx) {
    Xeno::Util::copy_tree( File::Spec->catdir( $ctx->src_dir, 'include' ), File::Spec->catdir( $ctx->stage_dir, 'include' ) );
};
on_test sub ($ctx) {
    $ctx->check_cxxsnippets(
        <<'CPP',
#include <bytepack/bytepack.hpp>
void test() {
    bytepack::binary_stream serializationStream(64);
}
CPP
        cxxflags => [ '-std=c++20', '-I' . File::Spec->catdir( $ctx->stage_dir, 'include' ) ]
    );
};
