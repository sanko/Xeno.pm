use v5.40;
use Xeno::Recipe;
name 'riscv32-esp-elf';
kind 'toolchain';
homepage 'https://github.com/espressif/crosstool-NG';
description 'crosstool-NG with support for RISC-V (esp32c*/esp32h*/esp32p4)';
license 'GPL-3.0-with-GCC-exception';
add_version '15.2.0' => sub ($ctx) {
    my $os_map = $ctx->is_windows     ? 'windows' : $ctx->is_plat('macosx') ? 'macosx' : 'linux';
    my $arch   = $ctx->is_arch('a64') ? 'arm64'   : $ctx->is_arch('a32')    ? 'armhf'  : 'x86_64';
    my $suf
        = $ctx->is_windows ? 'x86_64-w64-mingw32.zip' :
        $ctx->is_plat('macosx') ? ( $arch eq 'arm64' ? 'aarch64-apple-darwin.tar.xz' : 'x86_64-apple-darwin.tar.xz' ) :
        ( $arch eq 'arm64' ? 'aarch64-linux-gnu.tar.xz' : 'x86_64-linux-gnu.tar.xz' );
    my $ver_date = '20251204';
    return {
        url              => "https://github.com/espressif/crosstool-NG/releases/download/esp-15.2.0_$ver_date/riscv32-esp-elf-15.2.0_$ver_date-$suf",
        sha256           => 'c61488aa15f49146aae918267110f775a52c3cef3844cbf261f475ef97523c3d',
        strip_components => 1
    };
};
on_install sub ($ctx) {
    Xeno::Util::copy_tree( $ctx->src_dir, $ctx->stage_dir );
};
on_test sub ($ctx) {
    my $gcc = 'riscv32-esp-elf-gcc' . ( $ctx->is_windows ? '.exe' : '' );
    $ctx->run( $gcc, '--version' );
};
