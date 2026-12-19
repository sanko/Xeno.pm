use v5.40;
use File::Spec ();
use Xeno::Recipe;
use Xeno::Util ();
name 'avir';
kind 'library';
homepage 'https://github.com/avaneev/avir';
description 'High-quality pro image resizing / scaling C++ library, including a very fast Lanczos resizer';
license 'MIT';

# TODO: xmake declares kind library,headeronly.
add_urls 'https://github.com/avaneev/avir/archive/refs/tags/$(version).tar.gz', 'https://github.com/avaneev/avir.git';
add_version '3.1' => '8235740e578f86d08d03d3f7ae2a6893554c1ae17a061117475219fe3538a7d2';
add_version '3.0' => '011909d31cf782152a69f570563eb70700504f168174a6049b6acbb9b9f511ea';
on_install sub ($ctx) {
    my $inc = File::Spec->catdir( $ctx->stage_dir, 'include' );
    Xeno::Util::ensure_dir($inc);
    for my $f ( glob( File::Spec->catfile( $ctx->src_dir, '*.h' ) ) ) {
        Xeno::Util::copy_file( $f, File::Spec->catfile( $inc, ( File::Spec->splitpath($f) )[2] ) );
    }
};
on_test sub ($ctx) {

    # TODO: xmake test only checks has_cxxincludes("avir.h"); keep a lightweight include check.
    $ctx->check_cxxsnippets(
        <<'CPP',
#include <avir.h>
void test() { (void)0; }
CPP
        cxxflags => [ '-I' . File::Spec->catdir( $ctx->stage_dir, 'include' ) ]
    );
};
