use v5.40;
use File::Spec ();
use Xeno::Recipe;
use Xeno::Util ();
name 'aitoolkit';
kind 'library';
homepage 'https://linkdd.github.io/aitoolkit/';
description "Give a brain to your game's NPCs";
license 'MIT';

# TODO: xmake declares kind library,headeronly.
add_urls 'https://github.com/linkdd/aitoolkit/archive/refs/tags/$(version).tar.gz', 'https://github.com/linkdd/aitoolkit.git';
add_version 'v0.5.1' => '25ce3e5225d9ab3e4aa5b5cf41b790d17c8d6586a06fa70e18ae7aad7ca6ac26';
add_version 'v0.5.0' => 'e2f59412a6cdc7389f25f4b85847e81c39866d33367515bd02e38be4d54ac74c';
add_version 'v0.3.0' => '8cbe1d281235a3486c5840c7f9782f2b3b2ed181d76e8cbe83a2b1395d21ab8a';
on_install sub ($ctx) {
    Xeno::Util::copy_tree( File::Spec->catdir( $ctx->src_dir, 'include' ), File::Spec->catdir( $ctx->stage_dir, 'include' ) );
};
on_test sub ($ctx) {

    # TODO: xmake test uses has_cxxincludes("aitoolkit/fsm.hpp", {languages="c++20"}).
    $ctx->check_cxxsnippets(
        <<'CPP',
#include <aitoolkit/fsm.hpp>
void test() { }
CPP
        cxxflags => [ '-std=c++20', '-I' . File::Spec->catdir( $ctx->stage_dir, 'include' ) ]
    );
};
