use v5.40;
use Xeno::Recipe;
name 'muslcc';
kind 'toolchain';
homepage 'https://musl.cc/';
description 'Static cross- and native- musl-based toolchains.';
add_version '20210202' => sub ($ctx) {
    my $os_map = $ctx->is_windows     ? 'win'     : $ctx->is_plat('macosx') ? 'mac' : 'linux';
    my $arch   = $ctx->is_arch('a64') ? 'aarch64' : $ctx->is_arch('a32')    ? 'arm-linux-musleabi' : $ctx->is_arch('x86') ? 'i686' : 'x86_64';
    my $fname  = "$arch-linux-musl" . ( $arch =~ /arm/ ? '' : '' ) . "-cross.$os_map" . ( $os_map eq 'win' ? '.zip' : '.tgz' );
    return {
        url              => "https://github.com/xmake-mirror/musl.cc/releases/download/20210202/$fname",
        sha256           => '37ef7b69d4c4a20bb2c5e7e01ec7c60c1ac7de2c33b029eaa6c0d8b9e1869c6b',
        strip_components => 1
    };
};
on_install sub ($ctx) {
    Xeno::Util::copy_tree( $ctx->src_dir, $ctx->stage_dir );
};
on_test sub ($ctx) {
    my $gcc  = ( $ctx->is_arch('a64') ? 'aarch64-linux-musl' : 'x86_64-linux-musl' ) . '-gcc' . ( $ctx->is_windows ? '.exe' : '' );
    my $file = File::Spec->catfile( $ctx->build_dir, 'test.c' );
    Xeno::Util::write_text( $file, "int main() { return 0; }\n" );
    $ctx->run( $gcc, '-c', $file );
};
