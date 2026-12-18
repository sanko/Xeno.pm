use v5.40;
use File::Path qw[make_path];
use File::Spec ();
use Xeno::Recipe;
use Xeno::Version ();
name 'emscripten';
kind 'toolchain';
homepage 'https://emscripten.org/';
description 'Emscripten: An LLVM-to-WebAssembly Compiler.';
license 'MIT';
add_urls 'https://github.com/emscripten-core/emsdk/archive/refs/tags/$(version).tar.gz';
add_version '7.0.5'  => '919b7bfd409fcf53f1f438c94b6247b3331c33c0e92e51f8000d1bbe9441795f';
add_version '7.0.0'  => 'b2d153874f97b3c41f76b91239407d124c8d22f60a5e1a3f0a4ebc92a44479e4';
add_version '6.0.0'  => '85c35c690ff6747243cb439076835c2a870df8cc5e8d304fe0800c69f6f6e265';
add_version '5.0.7'  => '266df4b9644dde18303af05dce7d04854273b0bb527246cb7fb6a09591774ccf';
add_version '5.0.3'  => '9a44a58bca0a3ea594ea7340d9a726cb58c772144dd37406d1c4e921823a75eb';
add_version '4.0.23' => 'a91a4c1f42dbb0345faac093161e27d43e9b6964840d8c8d80976ab8d3eaf2d2';
add_version '4.0.12' => 'd972bf0909718f155aeb5627429230471c94b2a8a3047ee696e2690ec73961cb';
add_version '3.1.55' => '86a6af30e43d7b501772e5d2993457c924b73f1d1c0a3484a8c6c48452af549f';
add_version '3.1.42' => 'bbfb6374e2a0e49147edbfe371faa1a3280217aba301ec4674bc41c8c123942a';
add_version '3.1.25' => 'b8772e32043905b3af4b926f54ac7ca3faf5d5eb93105973c85c56ec60c832d5';
add_version '3.1.14' => 'd184dd6bc7700d5bacfa8c4b4ff7cd6bca2cbc7b5d1b19732fe8a84935e4a529';
add_version '1.39.8' => '37b8807cad1aa0a976bbbdee5d3c5efc03e59175efdc555721793824f8c591f4';
add_tool_deps 'python@3.x';
on_load sub ($ctx) {
    $ctx->add_pathenv( 'PATH', 'upstream/emscripten', '.' );
    $ctx->set_receipt_env( EMSDK => '.', EMSDK_NODE => '' );
    if ( $ctx->is_windows ) {
        $ctx->set_receipt_env( EMSDK_PYTHON => '', JAVA_HOME => '' );
    }
};
on_install sub ($ctx) {
    Xeno::Util::copy_tree( $ctx->src_dir, $ctx->stage_dir );
    my $py  = $ctx->tool_bin( 'python', 'python3' ) // 'python';
    my $ver = $ctx->version;
    $ctx->run_in( $ctx->stage_dir, $py, 'emsdk.py', 'install',  $ver );
    $ctx->run_in( $ctx->stage_dir, $py, 'emsdk.py', 'activate', $ver );
};
on_test sub ($ctx) {
    my $emcc = 'emcc' . ( $ctx->is_windows ? ( Xeno::Version::compare( $ctx->version, '6.0.0' ) >= 0 ? '.exe' : '.bat' ) : '' );
    $ctx->run( $emcc, '--version' );
};
