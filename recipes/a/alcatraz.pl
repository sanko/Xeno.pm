use v5.40;
use File::Spec ();
use Xeno::Recipe;
name 'alcatraz';
kind 'binary';
homepage 'https://github.com/weak1337/Alcatraz';
description 'x64 binary obfuscator';
git_url 'https://github.com/weak1337/Alcatraz.git';
add_urls 'https://github.com/weak1337/Alcatraz.git';
add_version '2023.07.14' => '739e65ebadaeb3f8206fb2199700725331465abb';
add_tool_deps 'xmake';
add_deps qw[asmjit zydis];
on_install sub ($ctx) {
    my $obf = File::Spec->catfile( $ctx->src_dir, 'Alcatraz', 'obfuscator', 'obfuscator.cpp' );
    if ( -f $obf ) {
        my $txt = Xeno::Util::read_bytes($obf);
        $txt =~ s/#include <iostream>/#include <iostream>\n#include <bit>/g;
        Xeno::Util::write_bytes( $obf, $txt );
    }
    my $xmake_lua = File::Spec->catfile( $ctx->src_dir, 'xmake.lua' );
    Xeno::Util::write_text( $xmake_lua, <<'LUA' );
add_rules("mode.debug", "mode.release")
add_requires("asmjit", "zydis")
set_languages("c++20")
target("alcatraz")
    set_kind("binary")
    add_files("Alcatraz/**.cpp")
    add_packages("asmjit", "zydis")
LUA
    my $xmake = $ctx->tool_bin('xmake') // 'xmake';
    $ctx->set_env( XMAKE_ROOT => 'y' );
    $ctx->run_src( $xmake, 'f',       '-y', '-p', $ctx->abi->xrepo_plat, '-a', $ctx->abi->xrepo_arch, '-m', 'release', '-k', 'binary' );
    $ctx->run_src( $xmake, 'build',   '-y', '-j', $ctx->jobs );
    $ctx->run_src( $xmake, 'install', '-y', '-o', $ctx->stage_dir );
};
on_test sub ($ctx) {
    $ctx->run('alcatraz');
};
