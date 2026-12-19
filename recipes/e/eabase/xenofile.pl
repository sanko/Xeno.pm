use v5.40;
use File::Spec ();
use Xeno::Recipe;
use Xeno::Util ();
name 'eabase';
kind 'library';
homepage 'https://github.com/electronicarts/EABase';
description 'EABase is a small set of header files that define platform-independent data types and platform feature macros.';
license 'BSD-3-Clause';

# TODO: xmake declares kind library,headeronly.
# TODO: xmake on_install is gated with on_install("!wasm"); Xeno has no platform-gated install.
add_urls 'https://github.com/electronicarts/EABase/archive/refs/tags/$(version).tar.gz';
add_urls 'https://github.com/electronicarts/EABase.git', { alias => 'git' };
add_version '2.09.05' => 'f85b98c96f1976aa013c8d6016c5e37a409633ac3fce843cd4ec0b89c67e6b7a';
add_patches '2.09.05', 'patches/2.09.05/add-arm64-windows.patch', 'c140e4587fdb1fc93b16df639da93aac5d331420b86f68363482be31f4bd2bfd';
add_version 'git:2.09.12' => '0699a15efdfd20b6cecf02153bfa5663decb653c';
on_install sub ($ctx) {
    Xeno::Util::copy_tree( File::Spec->catdir( $ctx->src_dir, 'include', 'Common', 'EABase' ),
        File::Spec->catdir( $ctx->stage_dir, 'include', 'EABase' ) );
};
on_test sub ($ctx) {

    # TODO: xmake test uses has_cxxfuncs("EA_LIMITS_DIGITS_U(int)", {includes="EABase/eabase.h"}).
    $ctx->check_cxxsnippets(
        <<'CPP',
#include <EABase/eabase.h>
void test() { int x = EA_LIMITS_DIGITS_U(int); (void)x; }
CPP
        cxxflags => [ '-std=c++17', '-I' . File::Spec->catdir( $ctx->stage_dir, 'include' ) ]
    );
};
