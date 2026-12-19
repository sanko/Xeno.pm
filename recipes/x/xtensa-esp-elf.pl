use v5.40;
use Xeno::Recipe;
name 'xtensa-esp-elf';
kind 'toolchain';
homepage 'https://github.com/espressif/crosstool-NG';
description 'crosstool-NG with support for Xtensa';
license 'GPL-3.0-with-GCC-exception';
add_version '15.2.0' => sub ($ctx) {
    my $os   = $ctx->is_windows     ? 'windows' : $ctx->is_plat('macosx') ? 'macosx' : 'linux';
    my $arch = $ctx->is_arch('a64') ? 'arm64'   : $ctx->is_arch('a32')    ? 'armel'  : 'x86_64';
    my $suf
        = $ctx->is_windows ? 'x86_64-w64-mingw32.zip' :
        $ctx->is_plat('macosx') ? ( $arch eq 'arm64' ? 'aarch64-apple-darwin.tar.xz' : 'x86_64-apple-darwin.tar.xz' ) :
        ( $arch eq 'arm64' ? 'aarch64-linux-gnu.tar.xz' : 'x86_64-linux-gnu.tar.xz' );
    return {
        url              => "https://github.com/espressif/crosstool-NG/releases/download/esp-15.2.0_20251204/xtensa-esp-elf-15.2.0_20251204-$suf",
        sha256           => 'efa1e337b5f64239674bf755b767969cbba7f4e66fe7c6ab8d19b650f56012a9',
        strip_components => 1
    };
};
on_install sub ($ctx) {
    Xeno::Util::copy_tree( $ctx->src_dir, $ctx->stage_dir );
};
on_test sub ($ctx) {
    my $gcc = 'xtensa-esp-elf-gcc' . ( $ctx->is_windows ? '.exe' : '' );
    $ctx->run( $gcc, '--version' );
};
