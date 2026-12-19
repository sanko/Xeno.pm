use v5.40;
use File::Copy qw(copy);
use File::Path qw(make_path);
use File::Spec ();
use Xeno::Recipe;
name 'cgltf';
kind 'library';
homepage 'https://github.com/jkuhlmann/cgltf';
description 'Single-file glTF 2.0 loader and writer written in C99';
license 'MIT';

# TODO: xmake declares kind library,headeronly.
add_urls 'https://github.com/jkuhlmann/cgltf/archive/refs/tags/$(version).tar.gz', 'https://github.com/jkuhlmann/cgltf.git';
add_version 'v1.15' => '84e352092e5cd6aab7f66de62ddb66beb5e6f18d412ca9d12950d7a55bfef25a';
add_version 'v1.14' => '2f3c97a6b989943f50e7d7f228688f6558fe37b1411c13a350e3560d061707d8';
add_version 'v1.13' => '053d5320097334767486c6e33d01dd1b1c6224eac82aac2d720f4ec456d8c50b';
on_install sub ($ctx) {
    my $inc = File::Spec->catdir( $ctx->stage_dir, 'include' );
    make_path($inc);
    for my $h (qw[cgltf.h cgltf_write.h]) {
        copy( File::Spec->catfile( $ctx->src_dir, $h ), File::Spec->catfile( $inc, $h ) ) or die "copy $h failed: $!";
    }
};
on_test sub ($ctx) {
    $ctx->check_cxxsnippets(
        <<'CPP',
#define CGLTF_IMPLEMENTATION
#include <cgltf.h>
int main() {
    cgltf_node node{};
    cgltf_float matrix[16];
    cgltf_node_transform_local(&node, matrix);
    return 0;
}
CPP
        cxxflags => [ '-std=c++11', '-I' . File::Spec->catdir( $ctx->stage_dir, 'include' ) ]
    );
};
