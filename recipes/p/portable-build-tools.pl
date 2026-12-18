use v5.40;
use Xeno::Recipe;
name 'portable_build_tools';
kind 'toolchain';
homepage 'https://github.com/Data-Oriented-House/PortableBuildTools';
description 'Portable VS Build Tools installer';
add_urls 'https://github.com/Data-Oriented-House/PortableBuildTools/releases/download/$(version)/PortableBuildTools.exe';
add_version 'v2.10.2' => 'f9655d514eb0e0b7cbfcbe43b0c1a3b82671e5f705059b1ccd70442415b3898e';
on_install sub ($ctx) {
    die "portable_build_tools only supports windows/msys\n" unless $ctx->is_windows;
    my $bin = File::Spec->catdir( $ctx->stage_dir, 'bin' );
    make_path($bin);
    my @exe = glob( File::Spec->catfile( $ctx->src_dir, '*.exe' ) );
    copy( $exe[0], File::Spec->catfile( $bin, 'PortableBuildTools.exe' ) ) if @exe;
};
on_test sub ($ctx) {
    $ctx->run( 'PortableBuildTools.exe', 'list' );
};
