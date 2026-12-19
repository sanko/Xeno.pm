use v5.40;
use Xeno::Recipe;
name 'arkari';
kind 'toolchain';
homepage 'https://github.com/KomiMoe/Arkari';
description 'Yet another llvm based obfuscator based on goron.';
license 'Apache-2.0';
add_version '19.1.3' => sub ($ctx) {
    my $llvm_ver = '19.1.3';
    my $obf_ver  = '1.6.0';
    return {
        url              => "https://github.com/KomiMoe/Arkari/releases/download/$llvm_ver/Win64-MT-$llvm_ver-obf$obf_ver.7z",
        sha256           => '9a181798ef3648cf8acb2f83941792f948d589a94b9d579a783b97331770ce93',
        strip_components => 0,
        format           => '7z'
    };
};
add_tool_deps '7z', when => { plat => 'windows' };
on_install sub ($ctx) {
    die "arkari only supports windows x64\n" unless $ctx->is_windows && $ctx->is_arch('x64');
    Xeno::Util::copy_tree( $ctx->src_dir, $ctx->stage_dir );
};
on_test sub ($ctx) {
    $ctx->run( 'llvm-config', '--version' );
};
