use v5.40;
use Xeno::Recipe;
name 'aui-toolbox';
kind 'binary';
homepage 'https://github.com/aui-framework/aui';
description 'Build tool for the AUI declarative UI toolkit';
license 'MPL-2.0';
add_urls 'https://github.com/aui-framework/aui/archive/refs/tags/$(version).tar.gz';
add_version 'v7.1.2' => 'a4cf965c50d75e20a319c9c8b231ad9c13c25a06ad303e1eb65d1ff141b1f85c';
add_tool_deps 'xmake';
add_deps 'aui', opts => { components => [qw[core crypt image]] };
on_install sub ($ctx) {
    my $xmake_lua = File::Spec->catfile( $ctx->src_dir, 'xmake.lua' );
    Xeno::Util::write_text( $xmake_lua, <<'LUA' );
add_rules("mode.release", "mode.debug")
target("aui.toolbox")
    set_kind("binary")
    add_files("tools/toolbox/**.cpp")
LUA
    my $xmake = $ctx->tool_bin('xmake') // 'xmake';
    $ctx->set_env( XMAKE_ROOT => 'y' );
    $ctx->run_src( $xmake, 'f',       '-y', '-p', $ctx->abi->xrepo_plat, '-a', $ctx->abi->xrepo_arch, '-m', 'release', '-k', 'binary' );
    $ctx->run_src( $xmake, 'build',   '-y', '-j', $ctx->jobs );
    $ctx->run_src( $xmake, 'install', '-y', '-o', $ctx->stage_dir );
};
on_test sub ($ctx) {
    $ctx->run( 'aui.toolbox' . ( $ctx->is_windows ? '.exe' : '' ) );
};
