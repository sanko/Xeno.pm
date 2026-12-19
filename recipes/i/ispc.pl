use v5.40;
use Xeno::Recipe;
name 'ispc';
kind 'toolchain';
homepage 'https://ispc.github.io/';
description 'Intel Implicit SPMD Program Compiler';
license 'BSD-3-Clause';
add_version '1.28.2' => sub ($ctx) {
    my $v = '1.28.2';
    if ( $ctx->is_windows ) {
        return {
            url              => "https://github.com/ispc/ispc/releases/download/v$v/ispc-v$v-windows.zip",
            sha256           => '25966868d97a6f9bc38501b864883558994189446476584e5e491476d540de17',
            strip_components => 1
        };
    }
    elsif ( $ctx->is_plat('macosx') ) {
        my $arch = $ctx->is_arch('a64') ? 'arm64' : 'x86_64';
        return {
            url    => "https://github.com/ispc/ispc/releases/download/v$v/ispc-v$v-macOS.$arch.tar.gz",
            sha256 => $ctx->is_arch('a64') ? '45b5b16b1c24a65fc704cb8bf3f76f166b1dab733532c9ad60b4a024f9526414' :
                'c3b613fb0250a4d2f89a08969068a294f5d1271fc8d0bd379529468e45ad49fb',
            strip_components => 1
        };
    }
    elsif ( $ctx->is_linux ) {
        my $arch = $ctx->is_arch('a64') ? 'aarch64' : 'x86_64';
        my $suf  = $ctx->is_arch('a64') ? 'aarch64' : '';
        return {
            url    => "https://github.com/ispc/ispc/releases/download/v$v/ispc-v$v-linux" . ( $suf ? ".$suf" : "" ) . ".tar.gz",
            sha256 => $ctx->is_arch('a64') ? 'c42267566b8c17a2a00668e168f56087b41e55cf1cea047dd0631cf512d011f7' :
                '32e611de1252cf1e09a6a13327f5746b8477f99e15ffa4cbd1b422386776688c',
            strip_components => 1
        };
    }
};
on_install sub ($ctx) {
    Xeno::Util::copy_tree( $ctx->src_dir, $ctx->stage_dir );
};
on_test sub ($ctx) {
    $ctx->run( 'ispc', '--version' );
};
