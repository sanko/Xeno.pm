use v5.40;
use Xeno::Recipe;
name 'zig';
kind 'toolchain';
homepage 'https://ziglang.org';
description 'Zig is a general-purpose programming language and toolchain for maintaining robust, optimal, and reusable software.';
license 'MIT';
version '0.13.0' => sub ($ctx) {
    my $os   = $ctx->is_windows     ? 'windows' : $ctx->is_plat('macosx') ? 'macos' : 'linux';
    my $arch = $ctx->is_arch('a64') ? 'aarch64' : 'x86_64';
    my $ext  = $ctx->is_windows     ? 'zip'     : 'tar.xz';
    return {
        url              => "https://ziglang.org/download/0.13.0/zig-$os-$arch-0.13.0.$ext",
        sha256           => '8b06ed1091b2269b700b3b07f8e3be3b833000841bae5aa6a09b1a8b4773effd',
        strip_components => 1
    };
};
build sub ($ctx) {
    Xeno::Util::copy_tree( $ctx->src_dir, $ctx->stage_dir );
};
test sub ($ctx) {
    $ctx->run( 'zig', 'version' );
};
