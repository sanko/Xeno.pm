use v5.40;
use File::Spec ();
use Xeno::Recipe;
use Xeno::Util ();
name 'clara';
kind 'library';
homepage 'https://github.com/catchorg/Clara';
description 'A simple to use, composable, command line parser for C++ 11 and beyond.';
license 'BSL-1.0';

# TODO: xmake declares library package (header-only by source layout).
add_urls 'https://github.com/catchorg/Clara/archive/v$(version).tar.gz';
add_version '1.1.5' => '767dc1718e53678cbea00977adcd0a8a195802a505aec3c537664cf25a173142';
on_install sub ($ctx) {
    Xeno::Util::copy_tree( File::Spec->catdir( $ctx->src_dir, 'include' ), File::Spec->catdir( $ctx->stage_dir, 'include' ) );
};
on_test sub ($ctx) {
    $ctx->check_cxxsnippets(
        <<'CPP',
#include <clara.hpp>
void test() {
    bool flag = false;
    auto p = clara::Opt(flag, "true|false")["-f"]("A flag");
    (void)p;
}
CPP
        cxxflags => [ '-std=c++11', '-I' . File::Spec->catdir( $ctx->stage_dir, 'include' ) ]
    );
};
