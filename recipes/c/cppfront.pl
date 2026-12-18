use v5.40;
use File::Path qw[make_path];
use File::Spec ();
use Xeno::Recipe;
name 'cppfront';
kind 'toolchain';
homepage 'https://github.com/hsutter/cppfront';
description 'A personal experimental C++ Syntax 2 -> Syntax 1 compiler';
license 'MIT';
driver 'custom';
add_urls 'https://github.com/hsutter/cppfront/archive/refs/tags/$(version).tar.gz';
add_version 'v0.8.1' => 'aff7c8106c1022d74dcd2e66452f8e7cbafeeecb61679f7116a383a1100cc4b5';
add_version 'v0.8.0' => '7fb573599960bc0a46a71ed103ff97adbf938d4a0df754dc952a44fdcacfc571';
add_version 'v0.7.4' => '028f44cc0cad26b51829e4abf7c5aedf8a31f852ab5dfbad54bb232f0a1d7447';
add_version 'v0.7.2' => 'fb44c6a65fa19b185ddf385dd3bfea05afe0bc8260382b7a8e3c75b3c9004cd6';
add_version 'v0.7.0' => 'd4ffb37d19a2b7c054d005cf4687439577ef2f3d93b340a342704e064cd1d047';
on_load sub ($ctx) {
    if ( $ctx->is_windows ) {
        my $vs = $ctx->abi->compiler // '';

        # ensure MSVC 2022+ is expected
    }
};
on_install sub ($ctx) {
    my $xmake_lua = File::Spec->catfile( $ctx->src_dir, 'xmake.lua' );
    Xeno::Util::write_text( $xmake_lua, <<'LUA' );
add_rules("mode.release", "mode.debug")
target("cppfront")
   set_kind("binary")
   add_files("source/*.cpp")
   add_includedirs("include")
   set_languages("c++20")
LUA
    my $xmake = $ctx->tool_bin('xmake') // 'xmake';
    $ctx->set_env( XMAKE_ROOT => 'y' );
    $ctx->run_src( $xmake, 'f', '-y', '-p', $ctx->abi->xrepo_plat, '-a', $ctx->abi->xrepo_arch, '-m', ( $ctx->is_debug ? 'debug' : 'release' ),
        '-k', 'binary' );
    $ctx->run_src( $xmake, 'build',   '-y', '-j', $ctx->jobs );
    $ctx->run_src( $xmake, 'install', '-y', '-o', $ctx->stage_dir );
    my $inc = File::Spec->catdir( $ctx->stage_dir, 'include' );
    Xeno::Util::copy_tree( File::Spec->catfile( $ctx->src_dir, 'include' ), $inc ) if -d File::Spec->catfile( $ctx->src_dir, 'include' );
};
on_test sub ($ctx) {
    my $src2 = File::Spec->catfile( $ctx->build_dir, 'main.cpp2' );
    Xeno::Util::write_text( $src2, <<'CPP2' );
main: () -> int =
    println("Hello world!\n");

println: (msg: _) -> int = {
    std::cout << "msg: " << msg;
    return 0;
}
CPP2
    $ctx->run( 'cppfront', '-o', 'main.cpp', 'main.cpp2' );
};
