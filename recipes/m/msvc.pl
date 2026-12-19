use v5.40;
use File::Spec ();
use Xeno::Recipe;
name 'msvc';
kind 'toolchain';
homepage 'https://visualstudio.microsoft.com/visual-cpp-build-tools/';
description 'Microsoft Visual C/C++ Compiler';
add_version '14.43.17' => {};
add_deps 'portable_build_tools', when => { plat => 'windows' };
add_deps 'python@3.x',           when => sub ($ctx) { !$ctx->is_windows };
add_deps 'msvc-wine',            when => sub ($ctx) { !$ctx->is_windows };
on_load sub ($ctx) {
    $ctx->set_receipt_env( DEVCMD => '1' );
};
on_install sub ($ctx) {
    if ( $ctx->is_windows ) {
        my $pbt    = $ctx->tool_bin('PortableBuildTools.exe') // 'PortableBuildTools.exe';
        my $target = $ctx->option('target')                   // 'x64';
        $ctx->run( $pbt, 'accept_license', "msvc=14.43.17", "sdk=26100", "host=x64", "env=none", "path=" . $ctx->stage_dir, "target=$target" );
    }
};
on_test sub ($ctx) {
    die "MSVC toolchain requires devcmd.bat\n" unless -f File::Spec->catfile( $ctx->stage_dir, 'devcmd.bat' );
};
