use v5.40;
use Xeno::Recipe;
name 'llvm-mingw';
kind 'toolchain';
homepage 'https://github.com/mstorsjo/llvm-mingw';
description 'An LLVM/Clang/LLD based mingw-w64 toolchain';
add_version '20240417' => sub ($ctx) {
    my $v    = '20240417';
    my $arch = $ctx->is_arch('a64') ? 'aarch64' : 'x86_64';
    if ( $ctx->is_windows ) {
        return {
            url              => "https://github.com/mstorsjo/llvm-mingw/releases/download/$v/llvm-mingw-$v-ucrt-$arch.zip",
            sha256           => 'afa69ac40f08721658bbd6826b633f3b54579d7ae4cab1f624cc6e2efd05bf0e',
            strip_components => 1
        };
    }
    elsif ( $ctx->is_linux ) {
        return {
            url              => "https://github.com/mstorsjo/llvm-mingw/releases/download/$v/llvm-mingw-$v-ucrt-ubuntu-20.04-$arch.tar.xz",
            sha256           => 'd28ce4168c83093adf854485446011a0327bad9fe418014de81beba233ce76f1',
            strip_components => 1
        };
    }
};
on_install sub ($ctx) {
    Xeno::Util::copy_tree( $ctx->src_dir, $ctx->stage_dir );
};
on_test sub ($ctx) {
    my $gcc = ( $ctx->is_arch('a64') ? 'aarch64-w64-mingw32-gcc' : 'x86_64-w64-mingw32-gcc' ) . ( $ctx->is_windows ? '.exe' : '' );
    $ctx->run( $gcc, '--version' );
};
