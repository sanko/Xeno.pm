use v5.40;
use File::Spec ();
use Xeno::Recipe;
use Xeno::Util ();
name 'choc';
kind 'library';
homepage 'https://github.com/Tracktion/choc';
description 'A collection of header only classes, permissively licensed, to provide basic useful tasks with the bare-minimum of dependencies.';
license 'ISC';

# TODO: xmake declares kind library,headeronly.
add_urls 'https://github.com/Tracktion/choc.git';
add_version '2025.01.27' => '6dfac9fec70eae9159e64dc55538d40a2171175e';
on_install sub ($ctx) {

    # xmake copies all files to include; keep source layout.
    Xeno::Util::copy_tree( $ctx->src_dir, File::Spec->catdir( $ctx->stage_dir, 'include' ) );
};
on_test sub ($ctx) {
    $ctx->check_cxxsnippets(
        <<'CPP',
#include <text/choc_StringUtilities.h>
void test() {
   choc::text::isDigit('1');
}
CPP
        cxxflags => [ '-std=c++17', '-I' . File::Spec->catdir( $ctx->stage_dir, 'include' ) ]
    );
};
