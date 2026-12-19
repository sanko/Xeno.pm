use v5.40;
use File::Spec ();
use Xeno::Recipe;
use Xeno::Util ();
name 'clipboard_lite';
homepage 'https://github.com/smasherprog/clipboard_lite';
description 'Cross platform clipboard library';
license 'MIT';
git_url 'https://github.com/smasherprog/clipboard_lite.git';
add_urls 'https://github.com/smasherprog/clipboard_lite.git';
add_version '2023.10.16' => 'ffff8f452af0c3587e9789ec40692d519c6170f0';
add_tool_deps 'xmake';
add_deps 'libx11', when => { plat => 'linux' };
add_syslinks qw[user32 gdi32 shlwapi], when => { plat => [qw(windows mingw)] };
add_syslinks 'pthread',                when => { plat => 'linux' };
add_frameworks qw[CoreFoundation Cocoa], when => { plat => 'macosx' };
on_install sub ($ctx) {
    my $xmake_lua = File::Spec->catfile( $ctx->src_dir, 'xmake.lua' );
    Xeno::Util::write_text( $xmake_lua, <<'LUA' );
add_rules("mode.debug", "mode.release")
if is_plat("linux") then
    add_requires("libx11")
end
set_languages("c++14")
target("clipboard_lite")
    set_kind("$(kind)")
    if is_plat("windows") and is_kind("shared") then
        add_rules("utils.symbols.export_all", {export_classes = true})
    end
    add_files("src/*.cpp")
    add_includedirs("include")
    add_headerfiles("include/Clipboard_Lite.h")
    if is_plat("windows", "mingw") then
        add_files("src/windows/*.cpp")
        add_includedirs("include/windows")
        add_syslinks("user32", "gdi32", "shlwapi")
    elseif is_plat("linux") then
        add_files("src/linux/*.cpp")
        add_includedirs("include/linux")
        add_syslinks("pthread")
        add_packages("libx11")
    elseif is_plat("macosx") then
        add_files("src/ios/*.mm")
        add_includedirs("include/ios")
        add_frameworks("CoreFoundation", "Cocoa")
    end
LUA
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
    $ctx->check_cxxsnippets(
        <<'CPP',
#include <Clipboard_Lite.h>
int main() {
    auto clipboard = SL::Clipboard_Lite::CreateClipboard();
    (void)clipboard;
    return 0;
}
CPP
        cxxflags => ( $ctx->is_msvc ? '/std:c++14' : '-std=c++14' )
    );
};
