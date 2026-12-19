use v5.40;
use File::Spec ();
use Xeno::Recipe;
use Xeno::Util ();
name 'base64-zhicheng';
kind 'library';
homepage 'https://github.com/zhicheng/base64';
description 'base64 c implementation';
license 'Public Domain';

# TODO: xmake on_install writes an inline xmake.lua and copies port/base64.def from package:scriptdir().
# Ported as a xenofile package dir with local port asset.
add_urls 'https://github.com/zhicheng/base64.git';
add_version '2019.09.08' => '81060e3338120b43d759ee8adfe24619370c5f36';
on_install sub ($ctx) {
    my $xmake_lua = File::Spec->catfile( $ctx->src_dir, 'xmake.lua' );
    Xeno::Util::write_text( $xmake_lua, <<'LUA' );
add_rules("mode.release", "mode.debug")
set_languages("c99")
target("base64")
    set_kind("$(kind)")
    add_files("base64.c")
    add_headerfiles("(*.h)")
    if is_plat("windows") and is_kind("shared") then
        add_files("*.def")
    end
LUA
    my $recipe_dir = File::Basename::dirname( $ctx->recipe->file_path );
    my $def_src    = File::Spec->catfile( $recipe_dir, 'port', 'base64.def' );
    Xeno::Util::copy_file( $def_src, File::Spec->catfile( $ctx->src_dir, 'base64.def' ) ) if -f $def_src;
    my $xmake = $ctx->tool_bin('xmake') // 'xmake';
    $ctx->set_env( XMAKE_ROOT => 'y' );
    $ctx->run_src(
        $xmake,                'f',  '-y',                  '-p',
        $ctx->abi->xrepo_plat, '-a', $ctx->abi->xrepo_arch, '-m',
        ( $ctx->is_debug ? 'debug' : 'release' ), '-k', ( $ctx->is_shared ? 'shared' : 'static' )
    );
    $ctx->run_src( $xmake, 'build',   '-y', '-j', $ctx->jobs );
    $ctx->run_src( $xmake, 'install', '-y', '-o', $ctx->stage_dir );
};
on_test sub ($ctx) {
    $ctx->check_csnippets(
        <<'C',
#include <base64.h>
#include <stdlib.h>
void test() {
    unsigned char encode[] = "foobar";
    unsigned int encodelen = 6;
    char *encode_out = (char*)malloc(BASE64_ENCODE_OUT_SIZE(encodelen));
    if (encode_out) {
        base64_encode(encode, encodelen, encode_out);
        free(encode_out);
    }
}
C
        cflags => [ '-I' . File::Spec->catdir( $ctx->stage_dir, 'include' ) ]
    );
};
