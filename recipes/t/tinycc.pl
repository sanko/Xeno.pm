use v5.40;
use File::Spec ();
use Xeno::Recipe;
name 'tinycc';
kind 'toolchain';
homepage 'https://bellard.org/tcc/';
description 'Tiny C Compiler';
add_version '0.9.27' => sub ($ctx) {
    if ( $ctx->is_windows ) {
        my $suf = $ctx->is_arch('x86') ? 'win32' : 'win64';
        return {
            url    => "http://download.savannah.gnu.org/releases/tinycc/tcc-0.9.27-$suf-bin.zip",
            sha256 => $ctx->is_arch('x86') ? '02e2bfe8c272a549b15e4bfa4507bd7e05304692af1761db6c1e8e88af675651' :
                '34a721949a2583fdff725312da092fa0f5f1f284b702e6f811c6954714faabb2',
            strip_components => 1
        };
    }
    return {
        url              => 'http://download.savannah.gnu.org/releases/tinycc/tcc-0.9.27.tar.bz2',
        sha256           => 'de23af78fca90ce32dff2dd45b3432b2334740bb9bb7b05bf60fdbfc396ceb9c',
        strip_components => 1
    };
};
on_install sub ($ctx) {
    if ( $ctx->is_windows ) {
        Xeno::Util::copy_tree( $ctx->src_dir, $ctx->stage_dir );
    }
    else {
        $ctx->run_in( $ctx->src_dir, './configure', '--prefix=' . $ctx->stage_dir );
        $ctx->run_in( $ctx->src_dir, 'make',        '-j' . $ctx->jobs );
        $ctx->run_in( $ctx->src_dir, 'make',        'install' );
    }
};
on_test sub ($ctx) {
    $ctx->run( 'tcc', '-v' );
};
