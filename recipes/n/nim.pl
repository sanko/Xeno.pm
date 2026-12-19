use v5.40;
use File::Spec ();
use Xeno::Recipe;
name 'nim';
kind 'toolchain';
homepage 'https://nim-lang.org/';
description 'Nim is a statically typed compiled systems programming language';
add_version '2.0.2' => sub ($ctx) {
    if ( $ctx->is_windows && $ctx->is_arch('x64') ) {
        return {
            url              => 'https://nim-lang.org/download/nim-2.0.2_x64.zip',
            sha256           => '948dbf8e3fdd1b5242e3d662fd25c50e9b2586e097be8a85c22d7db2bde70bad',
            strip_components => 1
        };
    }
    return {
        url              => 'https://github.com/nim-lang/Nim/archive/refs/tags/v2.0.2.tar.gz',
        sha256           => '2ca2f559d05e29f130cb4f319ebb93a98e7c0e2187716b17b2cb4e747f5ff798',
        strip_components => 1
    };
};
on_install sub ($ctx) {
    if ( $ctx->is_windows && !$ctx->is_arch('x64') && !$ctx->is_arch('x86') ) {
        Xeno::Util::copy_tree( $ctx->src_dir, $ctx->stage_dir );
    }
    else {
        my $sh = $ctx->is_windows ? 'build_all.bat' : './build_all.sh';
        $ctx->run_in( $ctx->src_dir, $sh );
        my $bin = File::Spec->catdir( $ctx->src_dir, 'bin' );
        Xeno::Util::copy_tree( $bin,          File::Spec->catdir( $ctx->stage_dir, 'bin' ) ) if -d $bin;
        Xeno::Util::copy_tree( $ctx->src_dir, $ctx->stage_dir );
    }
};
on_test sub ($ctx) {
    $ctx->run( 'nim',    '--version' );
    $ctx->run( 'nimble', '--version' );
};
