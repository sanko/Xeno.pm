use v5.40;
use Xeno::Recipe;
use Xeno::Version ();
name 'usd';
homepage 'https://www.openusd.org/';
description 'Universal Scene Description';
license 'Apache-2.0';
git_url 'https://github.com/PixarAnimationStudios/USD.git';
driver 'cmake';
add_urls(
    archive => 'https://github.com/PixarAnimationStudios/USD/archive/refs/tags/$(version).tar.gz',
    github  => 'https://github.com/PixarAnimationStudios/USD.git'
);
add_version 'v26.11.1'  => '7670896e224ba18cd3cdb7cb58c149eea71af0d83c1120bc7040c1e581c1a559';
add_version 'v26.08'    => '4bccbb95cddda1dbeef2f74a08b9456352f2aa91bfd4578c0c613009c7950149';
add_version 'v26.05'    => 'bf514f62ac9508d3c5b121dc1107f3b29bf3c954473b9b0bf8324b7cf04c64c1';
add_version 'v26.03'    => '590ea75ffa3ac0c35fdd080df04d61a696733b8f3d6a79bdc3f13f8077162d36';
add_version 'v25.11'    => 'c37c633b5037a4552f61574670ecca8836229b78326bd62622f3422671188667';
add_version 'v25.08'    => '2a93c2390ae35a3e312f3fb66e6f403a0e046893e3f0d706be82963345a08cb3';
add_version 'v25.05.01' => 'f424e8db26e063a1b005423ee52142e75c38185bbd4b8126ef64173e906dd50f';
add_version 'v25.05'    => '231faca9ab71fa63d6c1e0da18bda0c365f82d9bef1cfd4b3d3d6784c8d5fb96';
add_version 'v24.08'    => '6640bb184bf602c6df14fa4a83af6ac5ae1ab8d1d38cf7bb7decfaa9a7ad5d06';
add_version 'v24.05'    => '0352619895588efc8f9d4aa7004c92be4e4fa70e1ccce77e474ce23941c05828';
add_version 'v24.03'    => '0724421cff8ae04d0a7108ffa7c104e6ec3f7295418d4d50caaae767e59795ef';
add_version 'v23.02'    => 'a8eefff722db0964ce5b11b90bcdc957f3569f1cf1d44c46026ecd229ce7535d';
add_version 'v22.11'    => 'f34826475bb9385a9e94e2fe272cc713f517b987cbea15ee6bbc6b21db19aaae';
add_configs shared      => { type => 'bool', default => true,  description => 'Build shared libraries' };
add_configs monolithic  => { type => 'bool', default => false, description => 'Build single shared library' };
add_configs image       => { type => 'bool', default => false, description => 'Build imaging components' };
add_configs openimageio => { type => 'bool', default => false, description => 'Build OpenImageIO plugin' };
add_configs opencolorio => { type => 'bool', default => false, description => 'Build OpenColorIO plugin' };
add_configs materialx   => { type => 'bool', default => false, description => 'Enable MaterialX support' };
add_configs vulkan      => { type => 'bool', default => false, description => 'Enable Vulkan based components' };
add_configs python      => { type => 'bool', default => false, description => 'Enable Python based components for USD' };
add_configs usdview     => { type => 'bool', default => false, description => 'Build usdview' };
add_configs tools       => { type => 'bool', default => false, description => 'Build tools' };
add_tool_deps 'cmake';
on_load sub ($ctx) {
    if ( !$ctx->is_plat('macosx') && !$ctx->is_arch('x64') ) {
        die "package(usd) only supports x64 (or macOS)\n";
    }
    if ( $ctx->is_linux && ( $ctx->abi->compiler // '' ) eq 'clang' ) {
        if ( $ctx->version !~ /\A#/ && Xeno::Version::compare( $ctx->version, '25.08' ) >= 0 ) {
            die "package(usd >=v25.08) unsupported clang toolchain on Linux\n";
        }
    }
    $ctx->config_set( shared => true );
    $ctx->add_defines('NOMINMAX') if $ctx->is_windows;
    if ( $ctx->version =~ /\A#/ || Xeno::Version::compare( $ctx->version, 'v25.05' ) >= 0 ) {
        $ctx->add_requires('tbb');
    }
    else {
        $ctx->add_requires( 'tbb@2020.3', 'boost' );
    }
    if ( $ctx->option('image') ) {
        $ctx->add_requires( 'opensubdiv', opts => { glfw => false, ptex => false } );
        $ctx->add_requires('vulkansdk') if $ctx->option('vulkan');
    }
    $ctx->add_requires( 'openimageio', with => ['shared'] ) if $ctx->option('openimageio');
    $ctx->add_requires('opencolorio')                       if $ctx->option('opencolorio');
    $ctx->add_requires('materialx')                         if $ctx->option('materialx');
    $ctx->add_requires('python@>=3.9')                      if $ctx->option('python');
    #
    $ctx->add_pathenv( 'PYTHONPATH',          'lib/python' ) if $ctx->option('python');
    $ctx->add_pathenv( 'PATH',                'bin' )        if $ctx->option('tools');
    $ctx->add_pathenv( 'PATH',                'lib' );
    $ctx->add_pathenv( 'PXR_PLUGINPATH_NAME', 'lib/usd' );
};
on_install sub ($ctx) {
    my @configs = (
        '-DPXR_BUILD_TESTS=OFF',
        '-DPXR_BUILD_EXAMPLES=OFF',
        '-DPXR_BUILD_TUTORIALS=OFF',
        '-DTBB_USE_DEBUG_BUILD=OFF',
        '-DBoost_NO_BOOST_CMAKE=OFF',
        '-DPXR_BUILD_ALEMBIC_PLUGIN=OFF',
        '-DPXR_BUILD_EMBREE_PLUGIN=OFF',
        '-DPXR_ENABLE_PRECOMPILED_HEADERS=OFF',
        '-DCMAKE_BUILD_TYPE=' .             ( $ctx->is_debug              ? 'Debug' : 'Release' ),
        '-DBUILD_SHARED_LIBS=' .            ( $ctx->is_shared             ? 'ON'    : 'OFF' ),
        '-DPXR_BUILD_MONOLITHIC=' .         ( $ctx->option('monolithic')  ? 'ON'    : 'OFF' ),
        '-DPXR_BUILD_IMAGING=' .            ( $ctx->option('image')       ? 'ON'    : 'OFF' ),
        '-DPXR_BUILD_USD_IMAGING=' .        ( $ctx->option('image')       ? 'ON'    : 'OFF' ),
        '-DPXR_BUILD_OPENIMAGEIO_PLUGIN=' . ( $ctx->option('openimageio') ? 'ON'    : 'OFF' ),
        '-DPXR_BUILD_OPENCOLORIO_PLUGIN=' . ( $ctx->option('opencolorio') ? 'ON'    : 'OFF' ),
        '-DPXR_ENABLE_MATERIALX_SUPPORT=' . ( $ctx->option('materialx')   ? 'ON'    : 'OFF' ),
        '-DPXR_ENABLE_VULKAN_SUPPORT=' .    ( $ctx->option('vulkan')      ? 'ON'    : 'OFF' ),
        '-DPXR_ENABLE_PYTHON_SUPPORT=' .    ( $ctx->option('python')      ? 'ON'    : 'OFF' ),
        '-DPXR_BUILD_USDVIEW=' .            ( $ctx->option('usdview')     ? 'ON'    : 'OFF' ),
        '-DPXR_BUILD_USD_TOOLS=' .          ( $ctx->option('tools')       ? 'ON'    : 'OFF' )
    );
    push @configs, '-DCMAKE_COMPILE_PDB_OUTPUT_DIRECTORY=' if $ctx->is_windows;
    my %opts;
    $opts{cxflags} = '-D__TBB_NO_IMPLICIT_LINKAGE' if $ctx->is_windows;
    $ctx->cmake_install( \@configs, %opts );
};
on_test sub ($ctx) {
    $ctx->check_cxxsnippets(
        <<'CPP',
#include <pxr/usd/usd/stage.h>
int main() {
    auto stage = pxr::UsdStage::CreateInMemory();
    return stage ? 0 : 1;
}
CPP
        cxxflags => ( $ctx->is_msvc ? '/std:c++17' : '-std=c++17' )
    );
};
