use v5.40;
use File::Spec ();
use Xeno::Recipe;
use Xeno::Util ();
name 'asap';
kind 'library';
homepage 'https://github.com/mobius3/asap';
description 'A C++ header-only library for creating, displaying, iterating and manipulating dates';
license 'MIT';

# TODO: xmake declares kind library,headeronly.
add_urls 'https://github.com/mobius3/asap.git';
add_version '2023.04.21' => 'e39f2fe178de2ccba816d45811bf23ae0147fcb1';
on_install sub ($ctx) {
    Xeno::Util::copy_tree( File::Spec->catdir( $ctx->src_dir, 'include' ), File::Spec->catdir( $ctx->stage_dir, 'include' ) );
};
on_test sub ($ctx) {
    $ctx->check_cxxsnippets(
        <<'CPP',
#include <asap/asap.h>
void test() {
    asap::datetime d1;
}
CPP
        cxxflags => [ '-std=c++11', '-I' . File::Spec->catdir( $ctx->stage_dir, 'include' ) ]
    );
};
