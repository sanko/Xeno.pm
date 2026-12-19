use v5.40;
use File::Spec ();
use Xeno::Recipe;
use Xeno::Util ();
name 'access_private';
kind 'library';
homepage 'https://github.com/martong/access_private';
description 'Access private members and statics of a C++ class';
license 'MIT';

# TODO: xmake declares kind library,headeronly.
add_urls 'https://github.com/martong/access_private.git';
add_version '2024.02.01' => '9e47d135067ecfe569158b2f42ead9c6db9aaedf';
on_install sub ($ctx) {
    Xeno::Util::copy_tree( File::Spec->catdir( $ctx->src_dir, 'include' ), File::Spec->catdir( $ctx->stage_dir, 'include' ) );
};
on_test sub ($ctx) {
    $ctx->check_cxxsnippets(
        <<'CPP',
#include <access_private.hpp>
class A {
    int m_i = 3;
    int m_f(int p) { return 14 * p; }
};
ACCESS_PRIVATE_FIELD(A, int, m_i)
void test() {
    A a;
    auto &i = access_private::m_i(a);
    (void)i;
}
CPP
        cxxflags => [ '-std=c++11', '-I' . File::Spec->catdir( $ctx->stage_dir, 'include' ) ]
    );
};
