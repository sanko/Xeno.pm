use v5.40;
use File::Spec ();
use Xeno::Recipe;
use Xeno::Util ();
name 'commata';
kind 'library';
homepage 'https://furfurylic.github.io/commata/CommataSpecification.xml';
description 'Just another header-only C++17 CSV parser';
license 'Unlicense';

# TODO: xmake declares kind library,headeronly.
add_urls 'https://github.com/furfurylic/commata/archive/refs/tags/$(version)-rc.2.zip', 'https://github.com/furfurylic/commata.git';
add_version 'v1.1.0' => 'acaa569bfd8519872f59e07c7f37020ce853cb874f2e0a7b84e2190a781649f5';
add_version 'v1.0.1' => '4aec67cd6254baf1183e8a0faae691a7e0be21e888958cdc682237579804ea3d';
add_version 'v1.0.0' => '5f9ef542d10d5d04d296e609ae8931e09a157761c86630d71b2f397c6a205a75';
on_install sub ($ctx) {
    Xeno::Util::copy_tree( File::Spec->catdir( $ctx->src_dir, 'include' ), File::Spec->catdir( $ctx->stage_dir, 'include' ) );
};
on_test sub ($ctx) {
    $ctx->check_cxxsnippets(
        <<'CPP',
#include <commata/stored_table.hpp>
void test() {
    commata::stored_table table;
    (void)table;
}
CPP
        cxxflags => [ '-std=c++17', '-I' . File::Spec->catdir( $ctx->stage_dir, 'include' ) ]
    );
};
