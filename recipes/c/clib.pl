use v5.40;
use File::Spec ();
use Xeno::Recipe;
use Xeno::Util ();
name 'clib';
kind 'library';
homepage 'https://github.com/aheck/clib';
description 'Header-only library for C99 that implements the most important classes from GLib: GList, GHashTable and GString.';
license 'MIT';

# TODO: xmake declares kind library,headeronly.
add_urls 'https://github.com/aheck/clib.git';
add_version '2022.12.25' => 'fea69de62f0c2e01a46d02208073e2e976a5a237';
on_install sub ($ctx) {
    my $inc = File::Spec->catdir( $ctx->stage_dir, 'include' );
    Xeno::Util::ensure_dir($inc);
    for my $f ( glob( File::Spec->catfile( $ctx->src_dir, 'src', '*.h' ) ) ) {
        Xeno::Util::copy_file( $f, File::Spec->catfile( $inc, ( File::Spec->splitpath($f) )[2] ) );
    }
};
on_test sub ($ctx) {

    # TODO: xmake test uses has_cfuncs("g_string_insert", {includes="gstring.h"}).
    $ctx->check_csnippets(
        <<'C',
#include <gstring.h>
void test(void) { (void)&g_string_insert; }
C
        cflags => [ '-I' . File::Spec->catdir( $ctx->stage_dir, 'include' ) ]
    );
};
