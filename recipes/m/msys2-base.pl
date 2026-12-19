use v5.40;
use Xeno::Recipe;
name 'msys2-base';
kind 'toolchain';
homepage 'https://www.msys2.org/';
description 'Software Distribution and Building Platform for Windows';
add_urls 'https://github.com/msys2/msys2-installer/releases/download/2026.06.11/msys2-base-x86_64-20260611.tar.xz';
add_version '2026.06.11' => 'a2d047e8ee213c3c6a49a8de427eb1069df12207c0422ff1b3cbb5c905c34221';
on_load sub ($ctx) {
    $ctx->add_pathenv( 'PATH', 'usr/bin' );
};
on_install sub ($ctx) {
    Xeno::Util::copy_tree( $ctx->src_dir, $ctx->stage_dir );
};
on_test sub ($ctx) {
    $ctx->run( 'sh', '--version' );
};
