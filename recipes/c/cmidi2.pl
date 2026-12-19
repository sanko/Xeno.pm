use v5.40;
use File::Copy qw(copy);
use File::Path qw(make_path);
use File::Spec ();
use Xeno::Recipe;
name 'cmidi2';
kind 'library';
homepage 'https://github.com/atsushieno/cmidi2';
description 'header-only MIDI 2.0 UMP and MIDI-CI binary processor library';
license 'MIT';

# TODO: xmake declares kind library,headeronly.
add_urls 'https://github.com/atsushieno/cmidi2.git';
add_version '2025.06.25' => 'b48235949239250b7769f82a35893e9dc33f340e';
add_version '2023.08.07' => '8c7e2c218bb522bba6eabc6f55a6676e4a77138c';
on_install sub ($ctx) {
    my $inc = File::Spec->catdir( $ctx->stage_dir, 'include' );
    make_path($inc);
    copy( File::Spec->catfile( $ctx->src_dir, 'cmidi2.h' ), File::Spec->catfile( $inc, 'cmidi2.h' ) ) or die "copy cmidi2.h failed: $!";
};
on_test sub ($ctx) {

    # TODO: xmake test uses has_cfuncs("cmidi2_ump_get_num_bytes", {includes="cmidi2.h"}).
    $ctx->check_csnippets(
        <<'C',
#include <cmidi2.h>
void test(void) {
    (void)cmidi2_ump_get_num_bytes(0);
}
C
        cflags => [ '-I' . File::Spec->catdir( $ctx->stage_dir, 'include' ) ]
    );
};
