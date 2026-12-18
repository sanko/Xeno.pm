use v5.40;
use Xeno::Recipe;
name 'llvm-arm';
kind 'toolchain';
homepage 'https://github.com/ARM-software/LLVM-embedded-toolchain-for-Arm';
description 'A project dedicated to building LLVM toolchain for 32-bit Arm embedded targets.';
add_version '17.0.1' => sub ($ctx) {
    my $v = '17.0.1';
    if ( $ctx->is_windows ) {
        return {
            url =>
                "https://github.com/ARM-software/LLVM-embedded-toolchain-for-Arm/releases/download/release-$v/LLVMEmbeddedToolchainForArm-$v-Windows-x86_64.zip",
            sha256           => '0ac5aa29d53227bf71c546f7426dde302ad71f064dcae498c5eec0d99ede6739',
            strip_components => 1
        };
    }
    elsif ( $ctx->is_linux ) {
        my $suf = $ctx->is_arch('a64') ? 'AArch64' : 'x86_64';
        return {
            url =>
                "https://github.com/ARM-software/LLVM-embedded-toolchain-for-Arm/releases/download/release-$v/LLVMEmbeddedToolchainForArm-$v-Linux-$suf.tar.xz",
            sha256 => $ctx->is_arch('a64') ? 'becd922bec5d5e5683d824fa91ebabe5e0e286b97e209ebd3398f56f5b9ef4ed' :
                'eb7bff945d3c19589ab596a9829de6f05f86b73f52f80da253232360c99ea68f',
            strip_components => 1
        };
    }
};
on_install sub ($ctx) {
    Xeno::Util::copy_tree( $ctx->src_dir, $ctx->stage_dir );
};
on_test sub ($ctx) {
    $ctx->run( 'clang' . ( $ctx->is_windows ? '.exe' : '' ), '--version' );
};
