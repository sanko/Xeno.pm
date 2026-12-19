use v5.40;
use Xeno::Recipe;
name 'xclang';
kind 'toolchain';
homepage 'https://github.com/clice-io/xclang';
description 'A relocatable Clang toolchain with bundled Linux and Windows sysroots';
license 'Apache-2.0';
add_version '23.1.2' => sub ($ctx) {
    my $os   = $ctx->is_windows     ? 'w64-mingw32' : $ctx->is_plat('macosx') ? 'apple-darwin' : 'unknown-linux-gnu';
    my $arch = $ctx->is_arch('a64') ? 'aarch64'     : 'x86_64';
    return {
        url              => "https://github.com/clice-io/xclang/releases/download/23.1.2+10/xclang-23.1.2+10-$arch-$os.tar.xz",
        sha256           => '7ba24a2bff6275117e7b3f214850b3726f7cac2c5066d49e2b04f8aaa5685c24',
        strip_components => 1
    };
};
on_load sub ($ctx) {
    $ctx->add_pathenv( 'PATH', 'bin' );
};
on_install sub ($ctx) {
    Xeno::Util::copy_tree( $ctx->src_dir, $ctx->stage_dir );
};
on_test sub ($ctx) {
    $ctx->run( 'xclang',  '--version' );
    $ctx->run( 'clang++', '--version' );
    $ctx->run( 'llvm-ar', '--version' );
};
