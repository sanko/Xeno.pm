use v5.40;
use Xeno::Recipe;
name 'ogre-next';
homepage 'https://www.ogre3d.org/';
description 'scene-oriented, flexible 3D engine written in C++';
license 'MIT';
git_url 'https://github.com/OGRECave/ogre-next.git';
driver 'cmake';
add_urls(
    archive => 'https://github.com/OGRECave/ogre-next/archive/refs/tags/$(version).tar.gz',
    github  => 'https://github.com/OGRECave/ogre-next.git'
);
add_version 'v2.2.5' => 'b3b555386aa7ebf164a41451ad896bb3774521410944568ecec58f780d0725c4';
add_tool_deps 'cmake';
add_deps qw[zziplib freetype zlib assimp];
add_deps 'boost',                                               opts => { thread => true, date_time => true };
add_deps qw[libx11 libxt libxaw libxrandr libsm libice xtrans], when => { plat   => 'linux' };
add_syslinks 'pthread', when => { plat => 'linux' };
on_load sub ($ctx) {
    $ctx->add_include_dirs('include/OGRE');
    $ctx->add_defines('OGRE_STATIC_LIB') if $ctx->is_static;
};
on_install sub ($ctx) {
    my $src = File::Spec->catfile( $ctx->src_dir, 'Components', 'Hlms', 'Pbs', 'src', 'IrradianceField', 'OgreIrradianceField.cpp' );
    if ( -f $src ) {
        my $txt = Xeno::Util::read_bytes($src);
        $txt =~ s/\Q2áµƒ * 2áµ‡ = 2â¿\E//g;
        Xeno::Util::write_bytes( $src, $txt );
    }
    my @configs = (
        '-DOGRE_BUILD_SAMPLES2=OFF', '-DOGRE_BUILD_TESTS=OFF',
        '-DCMAKE_CXX_STANDARD=17', '-DCMAKE_BUILD_TYPE=' . ( $ctx->is_debug ? 'Debug' : 'Release' ),
        '-DOGRE_STATIC=' . ( $ctx->is_shared ? 'OFF' : 'ON' )
    );
    push @configs, '-DOGRE_BUILD_RENDERSYSTEM_GL3PLUS=OFF' if $ctx->is_plat('macosx');
    $ctx->cmake_install( \@configs );
};
on_test sub ($ctx) {
    $ctx->check_cxxsnippets(
        <<'CPP',
#include <OgreRoot.h>
int main() {
    Ogre::Root *root = nullptr;
    (void)root;
    return 0;
}
CPP
        cxxflags => ( $ctx->is_msvc ? '/std:c++17' : '-std=c++17' )
    );
};
