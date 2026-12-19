use v5.40;
use File::Copy qw(copy);
use File::Path qw(make_path);
use File::Spec ();
use Xeno::Recipe;
name 'clove-unit';
kind 'library';
homepage 'https://github.com/fdefelici/clove-unit';
description 'Single-Header Unit Testing framework for C (interoperable with C++) with test autodiscovery feature';
license 'MIT';

# TODO: xmake declares kind library,headeronly.
add_urls 'https://github.com/fdefelici/clove-unit/archive/refs/tags/$(version).tar.gz', 'https://github.com/fdefelici/clove-unit.git';
add_version 'v2.4.6' => 'ecdbd6c4b11bc1eb6e0e5022104f053cb5d1f1ef95e04499a6e29e21289e5063';
add_version 'v2.4.5' => 'e4db72612adf00d7c7c9512cb9990768f5f3e62a72039929b78ba17d5a6f4308';
add_version 'v2.4.4' => '25e611e1d4286c73d9cce7bbc99f83e00629551602351fec1edcbb669243e047';
on_install sub ($ctx) {
    my $inc = File::Spec->catdir( $ctx->stage_dir, 'include' );
    make_path($inc);
    copy( File::Spec->catfile( $ctx->src_dir, 'clove-unit.h' ), File::Spec->catfile( $inc, 'clove-unit.h' ) ) or die "copy clove-unit.h failed: $!";
};
on_test sub ($ctx) {
    $ctx->check_csnippets(
        <<'C',
#include <clove-unit.h>
CLOVE_TEST(test) {
    CLOVE_IS_TRUE(1);
}
C
        cflags => [ '-I' . File::Spec->catdir( $ctx->stage_dir, 'include' ) ]
    );
};
