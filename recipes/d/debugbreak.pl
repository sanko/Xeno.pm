use v5.40;
use File::Copy qw(copy);
use File::Path qw(make_path);
use File::Spec ();
use Xeno::Recipe;
name 'debugbreak';
kind 'library';
homepage 'https://github.com/scottt/debugbreak';
description 'break into the debugger programmatically';
license 'BSD-2-Clause';

# TODO: xmake declares kind library,headeronly.
add_urls 'https://github.com/scottt/debugbreak/archive/refs/tags/$(version).tar.gz', 'https://github.com/scottt/debugbreak.git';
add_version 'v1.0' => '62089680cc1cd0857519e2865b274ed7534bfa7ddfce19d72ffee41d4921ae2f';
on_install sub ($ctx) {
    my $inc = File::Spec->catdir( $ctx->stage_dir, 'include' );
    make_path($inc);
    copy( File::Spec->catfile( $ctx->src_dir, 'debugbreak.h' ), File::Spec->catfile( $inc, 'debugbreak.h' ) ) or die "copy debugbreak.h failed: $!";
};
on_test sub ($ctx) {

    # TODO: xmake test uses has_cfuncs("debug_break()", {includes="debugbreak.h"}).
    $ctx->check_csnippets(
        <<'C',
#include <debugbreak.h>
void test(void) {
    /* do not execute debug_break() in test */
    (void)&debug_break;
}
C
        cflags => [ '-I' . File::Spec->catdir( $ctx->stage_dir, 'include' ) ]
    );
};
