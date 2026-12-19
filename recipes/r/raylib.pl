use v5.40;
use File::Copy qw[copy];
use File::Glob qw[bsd_glob];
use File::Path qw[make_path];
use File::Spec ();
use Xeno::Recipe;
use Xeno::Version ();
name 'raylib';
homepage 'https://www.raylib.com/';
description 'A simple and easy-to-use library to enjoy videogames programming.';
license 'zlib';
git_url 'https://github.com/raysan5/raylib.git';
my %VERSIONS = (
    '6.2' => {
        src => 'df7a13129b1bec9e73a6962efff170beba310ee6eab8f94cd000b7316b4db5ee',
        mac => '100437734a44d56ed9d2a1c4b249dbfc6d6cc3477a45e306f9f56fe5f1e2b4ef'
    },
    '6.0' => {
        src => '2b3ee1e2120c7a0796b33062c7e9a694dd8a8caa56a96319ac8c8ecf54a90d0b',
        mac => '6ae5947fbd36aee4c280e3a2b3e1893316c433e292bda6e94e0f2b037498ad70'
    },
    '5.5' => {
        src => 'aea98ecf5bc5c5e0b789a76de0083a21a70457050ea4cc2aec7566935f5e258e',
        mac => '930c67b676963c6cffbd965814664523081ecbf3d30fc9df4211d0064aa6ba39'
    },
    '5.0' => {
        src => '98f049b9ea2a9c40a14e4e543eeea1a7ec3090ebdcd329c4ca2cf98bc9793482',
        mac => '48e477d3dde2e20220572c9f93a332c48cf378fc1e1f205454b975180085565c'
    },
    '4.5.0' => {
        src => '163378604f2293ea5ebf3238f50c8926addde72d1a6bc8998ac2e96074ba8af8',
        mac => '63deb87ffc32e5eb2023ba763aaea2cb5f41bd37bbc07760651efe251bd76f3d'
    },
    '4.2.0' => {
        src => '676217604a5830cb4aa31e0ede0e4233c942e2fc5c206691bded58ebcd82a590',
        mac => '5f79c103b82c577698b01c7b2c166d0c2b51615886b7fabdc671199f0aaf4b38'
    },
    '4.0.0' => {
        src => '11f6087dc7bedf9efb3f69c0c872f637e421d914e5ecea99bbe7781f173dc38c',
        mac => 'be73734815a7ef4eb3130f4a2ecaabb2059602745ae6ce1173201a74034c2ec9'
    },
    '3.7.0' => {
        src => '7bfdf2e22f067f16dec62b9d1530186ddba63ec49dbd0ae6a8461b0367c23951',
        mac => '439dc1851dd1b7f385f4caf4f5c7191dda90add9d8d531e5e74702315e432003'
    },
    '3.5.0' => {
        src => '761985876092fa98a99cbf1fef7ca80c3ee0365fb6a107ab901a272178ba69f5',
        mac => '9b9be75fe1b231225c91a6fcf5ed9c24cbf03c6193f917e40e4655ef27f281e2'
    },
    '3.0.0' => {
        src => '164d1cc1710bb8e711a495e84cc585681b30098948d67d482e11dc37d2054eab',
        mac => '8244898b09887f29baa9325b5ae47c30ec0f45dc15b4f740178c65af068b3141'
    },
    '2.5.0' => {
        src => 'fa947329975bdc9ea284019f0edc30ca929535dc78dcf8c19676900d67a845ac',
        mac => 'e9ebdf70ad4912dc9f3c7965dc702d5c61f2841aeae521e8dd3b0a96a9d82d58'
    }
);

for my $v (qw[6.2 6.0 5.5 5.0 4.5.0 4.2.0 4.0.0 3.7.0 3.5.0 3.0.0 2.5.0]) {
    add_version $v => sub ($ctx) {
        if ( $ctx->is_plat('macosx') && $ctx->is_arch('x64') && $ctx->is_static ) {
            my $sub = Xeno::Version::compare( $v, '3.5.0' ) >= 0 ? "$v/raylib-${v}_macos" : "$v/raylib-${v}-macOS";
            return { url => "https://github.com/raysan5/raylib/releases/download/$sub.tar.gz", sha256 => $VERSIONS{$v}{mac}, strip_components => 1 };
        }
        return [
            { url     => "https://github.com/raysan5/raylib/archive/$v.tar.gz", sha256 => $VERSIONS{$v}{src}, strip_components => 1 },
            { git_url => 'https://github.com/raysan5/raylib.git', ref => $v }
        ];
    };
}
add_configs shared => { type => 'bool', default => sub ($ctx) { $ctx->abi->is_shared }, description => 'Build shared library' };
add_configs wayland => { type => 'bool', default => false, description => 'Use Wayland instead of X11 on Linux' };
add_tool_deps 'cmake@>=3.11', when => sub ($ctx) {
    !( $ctx->is_plat('macosx') && $ctx->is_arch('x64') && $ctx->is_static );
};
add_frameworks qw[CoreVideo CoreGraphics AppKit IOKit CoreFoundation Foundation QuartzCore OpenGL], when => { plat => 'macosx' };
add_syslinks qw[gdi32 user32 winmm shell32 opengl32], when => { plat => [qw(windows mingw)] };
add_syslinks qw[pthread dl m GL],                     when => { plat => 'linux' };
add_syslinks qw[log android EGL GLESv2 OpenSLES m],   when => { plat => 'android' };
add_deps qw[libx11 libxrandr libxrender libxinerama libxcursor libxi libxfixes libxext],
    when => sub ($ctx) { $ctx->is_linux && !$ctx->option('wayland') };
my sub _needs_mesa_override () {
    return false unless $^O eq 'linux';
    return true if -d '/sys/bus/virtio/drivers/virtio_gpu';             # Active VirtIO GPU kernel driver (VirGL / crosvm / QEMU / UTM)
    return true if -e '/dev/wl0' || defined $ENV{SOMMELIER_VERSION};    # ChromeOS Crostini container specifics
    for my $dev ( glob('/sys/class/drm/card*/device/driver') ) {        # Check sysfs DRM drivers for virtio
        my $target = eval { readlink($dev) } // '';
        return true if $target =~ /virtio_gpu/i;
    }
    return false;
}
on_load sub ($ctx) {
    if ( $ctx->is_wasm ) {
        $ctx->add_ldflags( '-sUSE_GLFW=3', '-sASSERTIONS=1', '-sWASM=1', '-sASYNCIFY', '-sGL_ENABLE_GET_PROC_ADDRESS=1' );
    }
    elsif ( $ctx->is_android ) {
        $ctx->add_ldflags('-Wl,--wrap=fopen');
    }
    if ( $ctx->is_linux && _needs_mesa_override() ) {    # Crostini / VirGL virtualized GPU requires Mesa override to expose 3.3 Core Profile
        $ctx->set_receipt_env( MESA_GL_VERSION_OVERRIDE => '3.3' );
    }
};
on_install sub ($ctx) {
    if ( $ctx->is_plat('macosx') && $ctx->is_arch('x64') && $ctx->is_static ) {
        my $inc = File::Spec->catdir( $ctx->stage_dir, 'include' );
        my $lib = File::Spec->catdir( $ctx->stage_dir, 'lib' );
        make_path( $inc, $lib );
        for my $h ( bsd_glob( File::Spec->catfile( $ctx->src_dir, 'include', '*.h' ) ) ) {
            my $base = ( File::Spec->splitpath($h) )[2];
            copy( $h, File::Spec->catfile( $inc, $base ) ) or die $!;
        }
        copy( File::Spec->catfile( $ctx->src_dir, 'lib', 'libraylib.a' ), File::Spec->catfile( $lib, 'libraylib.a' ) ) or die $!;
        return;
    }
    my @configs = (
        '-DBUILD_EXAMPLES=OFF',
        '-DCMAKE_BUILD_TYPE=' .  ( $ctx->is_debug  ? 'Debug' : 'Release' ),
        '-DBUILD_SHARED_LIBS=' . ( $ctx->is_shared ? 'ON'    : 'OFF' )
    );
    if ( $ctx->is_linux ) {
        if ( $ctx->option('wayland') ) {
            push @configs, '-DGLFW_BUILD_WAYLAND=ON', '-DGLFW_BUILD_X11=OFF';
        }
        else {
            push @configs, '-DGLFW_BUILD_X11=ON', '-DGLFW_BUILD_WAYLAND=OFF';
        }
    }
    elsif ( $ctx->is_wasm ) {
        push @configs, '-DPLATFORM=Web';
    }
    elsif ( $ctx->is_android ) {
        my $abi_str = $ctx->is_arch('a64') ? 'arm64-v8a' : $ctx->is_arch('a32') ? 'armeabi-v7a' : $ctx->arch;
        push @configs, '-DPLATFORM=Android', "-DANDROID_ABI=$abi_str", '-DOPENGL_API=ES2', '-DUSE_EXTERNAL_GLFW=OFF';
    }
    $ctx->cmake_install( \@configs );
};
on_test sub ($ctx) {
    $ctx->check_cxxsnippets(
        <<'CPP',
#include <raylib.h>
int main() {
    void *fn = (void *)&InitWindow;
    return fn ? 0 : 1;
}
CPP
        cxxflags => ( $ctx->is_msvc ? '/std:c++11' : '-std=c++11' )
    );
};
