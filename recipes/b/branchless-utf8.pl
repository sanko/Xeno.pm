use v5.40;
use File::Spec ();
use Xeno::Recipe;
use Xeno::Util ();
name 'branchless-utf8';
kind 'library';
homepage 'https://github.com/skeeto/branchless-utf8';
description 'Branchless UTF-8 decoder';

# TODO: xmake declares kind library,headeronly; no license field in xmake.
add_urls 'https://github.com/skeeto/branchless-utf8.git';
add_version '2022.08.30' => 'e4d82fd5ddae98658f8c129006e3bc5acd0ae9f1';
on_install sub ($ctx) {
    my $inc = File::Spec->catdir( $ctx->stage_dir, 'include' );
    Xeno::Util::ensure_dir($inc);
    for my $f ( glob( File::Spec->catfile( $ctx->src_dir, '*.h' ) ) ) {
        Xeno::Util::copy_file( $f, File::Spec->catfile( $inc, ( File::Spec->splitpath($f) )[2] ) );
    }
};
on_test sub ($ctx) {

    # TODO: xmake test uses has_cfuncs("utf8_decode", {includes="utf8.h"}).
    $ctx->check_csnippets(
        <<'C',
#include <utf8.h>
void test(void) {
    (void)&utf8_decode;
}
C
        cflags => [ '-I' . File::Spec->catdir( $ctx->stage_dir, 'include' ) ]
    );
};
