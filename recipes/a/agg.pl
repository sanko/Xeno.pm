use v5.40;
use File::Spec ();
use Xeno::Recipe;
use Xeno::Util ();
name 'agg';
homepage 'https://agg.sourceforge.net/antigrain.com/index.html';
description 'Anti-Grain Geometry: A High Quality Rendering Engine for C++';
license 'BSD-3-Clause';
git_url 'https://github.com/aggeom/agg-2.6.git';
driver 'cmake';
add_urls( archive => 'https://github.com/aggeom/agg-2.6/archive/refs/tags/agg-$(version).zip', github => 'https://github.com/aggeom/agg-2.6.git' );
add_version '2.7.1' => 'd7b86cdf55282e798aba43194a87705ad30ba950b5723144524e08fe8477db80';
add_configs shared   => { type => 'bool', default => false, description => 'Build shared library' };
add_configs freetype => { type => 'bool', default => false, description => 'Use Freetype library' };
add_tool_deps 'cmake';
add_deps qw[libx11 libxext], when => { plat => [qw(macosx linux)] };
on_load sub ($ctx) {
    $ctx->config_set( shared   => false );
    $ctx->config_set( freetype => false );
    $ctx->add_libs(qw[aggctrl aggplatform agg]);
    $ctx->add_requires('freetype') if $ctx->option('freetype');
};
on_install sub ($ctx) {
    my $cm = File::Spec->catfile( $ctx->src_dir, 'src', 'platform', 'CMakeLists.txt' );
    if ( -f $cm ) {
        my $txt = Xeno::Util::read_bytes($cm);
        $txt =~ s/\QIF(APPLE)\E/IF(FALSE)/g;
        Xeno::Util::write_bytes( $cm, $txt );
    }
    my @configs
        = ( '-DCMAKE_BUILD_TYPE=' . ( $ctx->is_debug ? 'Debug' : 'Release' ), '-Dagg_USE_FREETYPE=' . ( $ctx->option('freetype') ? 'ON' : 'OFF' ) );
    $ctx->cmake_install( \@configs );
};
on_test sub ($ctx) {
    $ctx->check_cxxsnippets(
        <<'CPP',
#include <agg/agg_rasterizer_scanline_aa.h>
int main() {
    agg::rasterizer_scanline_aa<> ras;
    ras.reset();
    return 0;
}
CPP
        cxxflags => ( $ctx->is_msvc ? '/std:c++11' : '-std=c++11' )
    );
};
