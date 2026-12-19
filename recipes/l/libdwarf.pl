use v5.40;
use File::Copy qw[copy];
use File::Glob qw[bsd_glob];
use File::Path qw[make_path];
use File::Spec;
use Xeno::Recipe;
use Xeno::Util;
use Xeno::Version;
name 'libdwarf';
homepage 'https://www.prevanders.net/dwarf.html';
description 'Libdwarf is a C library intended to simplify reading (and writing) applications using DWARF2, DWARF3, DWARF4 and DWARF5';
license 'LGPL-2.1';
git_url 'https://github.com/davea42/libdwarf-code.git';
driver 'cmake';
add_urls(
    archive => 'https://github.com/davea42/libdwarf-code/releases/download/v$(version)/libdwarf-$(version).tar.xz',
    github  => 'https://github.com/davea42/libdwarf-code.git'
);
add_version '2.3.4'  => '099e338ee44e4e34817c8ecce5a88c591dc03a60abeb86f9180f0b89357821a8';
add_version '2.3.3'  => 'bde13d1c49be6f2467326a6e0b3919247471455d16eefc3c6be26c7d4baca36a';
add_version '2.3.2'  => '7992e7b9019ebfabdda5773e86243517c48cf89fafed3209e853692bc9573efd';
add_version '2.3.1'  => '28cf9a5d27aceff5c1f906244a4fe7ae208e41d20a6d8fc7e091c633a40b6e97';
add_version '2.3.0'  => 'a153e8101828a478f88d18341267b59c19a3fc794bea47388347ce994ba90c17';
add_version '2.2.0'  => '54c0abbbeb4190bd1babb5d28574d2b20c2309343ec764cc7ca611e527ee4a42';
add_version '2.1.0'  => '461bd29cbb9a41c26a25b0e527c3736c772bb7a89f6260d1edb39ab105226e06';
add_version '2.0.0'  => 'c3d1db72a979e14ee60b93010f0698d30fc1bca4eb1341006783d4e9c9ec7e72';
add_version '0.12.0' => '444dc1c5176f04d3ebc50341552a8b2ea6c334f8f1868a023a740ace0e6eae9f';
add_version '0.11.1' => 'b5be211b1bd0c1ee41b871b543c73cbff5822f76994f6b160fc70d01d1b5a1bf';
add_version '0.11.0' => '846071fb220ac1952f9f15ebbac6c7831ef50d0369b772c07a8a8139a42e07d2';
add_version '0.10.1' => 'b511a2dc78b98786064889deaa2c1bc48a0c70115c187900dd838474ded1cc19';
add_version '0.10.0' => '17b7143c4b3e5949d1578c43e8f1e2abd9f1a47e725e6600fe7ac4833a93bb77';
add_version '0.9.2'  => 'c1cd51467f9cb8459cd27d4071857abc56191cc5d4182d8bdd7744030f88f830';
add_version '0.9.1'  => '877e81b189edbb075e3e086f6593457d8353d4df09b02e69f3c0c8aa19b51bf4';
add_version '0.9.0'  => 'd3cad80a337276a7581bb90ebcddbd743484a99a959157c066dd30f7535db59b';
add_version '0.8.0'  => '771814a66b5aadacd8381b22d8a03b9e197bd35c202d27e19fb990e9b6d27b17';
add_configs tools  => { type => 'bool', default => false, description => 'Build tools' };
add_configs shared => { type => 'bool', default => true,  description => 'Build shared library' };
add_tool_deps 'cmake';
add_deps 'zlib', 'zstd';
on_load sub ($ctx) {

    # BUILD_SHARED / BUILD_NON_SHARED are deprecated since 2.3.3
    if ( $ctx->version =~ /\A#/ || Xeno::Version::compare( $ctx->version, '2.3.3' ) >= 0 ) {
        $ctx->config_set( shared => true );
    }
    if ( $ctx->is_plat(qw[windows mingw]) && $ctx->is_static ) {
        $ctx->add_defines('LIBDWARF_STATIC=1');
    }
};
my sub replace_in_file ( $path, $old, $new ) {
    return unless -f $path;
    my $txt = Xeno::Util::read_bytes($path);
    $txt =~ s/\Q$old\E/$new/g;
    Xeno::Util::write_bytes( $path, $txt );
}
on_install sub ($ctx) {
    my $src  = $ctx->src_dir;
    my $ver  = $ctx->version;
    my $zstd = $ctx->dep('zstd');
    if ( !$zstd || $zstd->source ne 'system' ) {
        if ( $ver =~ /\A#/ || Xeno::Version::compare( $ver, '0.9.2' ) >= 0 ) {
            replace_in_file( File::Spec->catfile( $src, 'CMakeLists.txt' ), 'find_package(zstd)', 'find_package(zstd CONFIG REQUIRED)' );
            replace_in_file( File::Spec->catfile( $src, 'src', 'lib', 'libdwarf', 'CMakeLists.txt' ),
                'install(FILES "${PROJECT_SOURCE_DIR}/cmake/Findzstd.cmake" DESTINATION "${CMAKE_INSTALL_LIBDIR}/cmake/libdwarf")', '' );
        }
        else {
            replace_in_file( File::Spec->catfile( $src, 'CMakeLists.txt' ), 'find_package(ZSTD)', 'find_package(zstd CONFIG REQUIRED)' );
            replace_in_file( File::Spec->catfile( $src, 'src', 'lib', 'libdwarf', 'CMakeLists.txt' ),
                'install(FILES "${PROJECT_SOURCE_DIR}/cmake/FindZSTD.cmake" DESTINATION "${CMAKE_INSTALL_LIBDIR}/cmake/libdwarf")', '' );
        }
    }
    replace_in_file( File::Spec->catfile( $src, 'CMakeLists.txt' ), 'set(CMAKE_MSVC_RUNTIME_LIBRARY "MultiThreaded$<$<CONFIG:Debug>:Debug>")', '' );
    if ( !$ctx->option('tools') ) {
        replace_in_file( File::Spec->catfile( $src, 'CMakeLists.txt' ), 'add_subdirectory(src/bin/dwarfdump)', '' );
    }
    if ( $ctx->is_windows ) {
        my $priv = File::Spec->catfile( $src, 'src', 'lib', 'libdwarf', 'libdwarf_private.h' );
        replace_in_file( $priv, 'typedef long long off_t;', '#include <sys/types.h>' );
        replace_in_file( $priv, 'typedef long off_t;',      '#include <sys/types.h>' );
    }
    my @configs = (
        '-DCMAKE_BUILD_TYPE=' . ( $ctx->is_debug        ? 'Debug' : 'Release' ),
        '-DBUILD_SHARED=' .     ( $ctx->is_shared       ? 'ON'    : 'OFF' ),
        '-DBUILD_NON_SHARED=' . ( $ctx->is_shared       ? 'OFF'   : 'ON' ),
        '-DBUILD_DWARFDUMP=' .  ( $ctx->option('tools') ? 'ON'    : 'OFF' ),
        '-DBUILD_DWARFGEN=' .   ( $ctx->option('tools') ? 'ON'    : 'OFF' )
    );
    $ctx->cmake_install( \@configs );
    if ( $ver =~ /\A#/ || Xeno::Version::compare( $ver, '0.9.1' ) >= 0 ) {
        my $inc_root = File::Spec->catdir( $ctx->stage_dir, 'include' );
        my $sub_inc  = File::Spec->catdir( $inc_root,       'libdwarf' );
        make_path($sub_inc);
        for my $hdr ( bsd_glob( File::Spec->catfile( $inc_root, '*.h' ) ) ) {
            next unless -f $hdr;
            my $base = ( File::Spec->splitpath($hdr) )[2];
            copy( $hdr, File::Spec->catfile( $sub_inc, $base ) ) or die "Copy failed: $!\n";
        }
    }
    $ctx->add_libs('dwarf') if $ctx->is_plat(qw[windows mingw]);
};
on_test sub ($ctx) {
    $ctx->check_csnippets(<<'C');
#include <libdwarf/libdwarf.h>
int main(void) {
    void *fn = (void *)&dwarf_debug_addr_by_index;
    return fn ? 0 : 1;
}
C
};
