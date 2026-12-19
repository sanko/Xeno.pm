use v5.40;
use File::Spec ();
use Xeno::Recipe;
name 'appimage';
kind 'binary';
homepage 'https://appimage.org/';
description 'AppImage packaging tool (appimagetool) for creating AppImage files';
license 'MIT';
add_version '13.0' => sub ($ctx) {
    my $arch = $ctx->is_arch('x64') ? 'x86_64' : $ctx->is_arch('a64') ? 'aarch64' : 'i686';
    return {
        url    => "https://github.com/AppImage/AppImageKit/releases/download/13.0/appimagetool-$arch.AppImage",
        sha256 => $arch eq 'x86_64' ? 'df3baf5ca5facbecfc2f3fa6713c29ab9cefa8fd8c1eac5d283b79cab33e4acb' :
            '334e77beb67fc1e71856c29d5f3f324ca77b0fde7a840fdd14bd3b88c25c341f',
        strip_components => 0
    };
};
add_configs extract_and_run => { type => 'bool', default => true, description => 'Enable APPIMAGE_EXTRACT_AND_RUN environment variable' };
on_load sub ($ctx) {
    $ctx->set_receipt_env( APPIMAGE_EXTRACT_AND_RUN => '1' ) if $ctx->option('extract_and_run');
};
on_install sub ($ctx) {
    die "appimage only supports linux\n" unless $ctx->is_linux;
    my $bin = File::Spec->catdir( $ctx->stage_dir, 'bin' );
    make_path($bin);
    my @app = glob( File::Spec->catfile( $ctx->src_dir, '*' ) );
    copy( $app[0], File::Spec->catfile( $bin, 'appimagetool' ) ) if @app;
    chmod 0755, File::Spec->catfile( $bin, 'appimagetool' );
};
on_test sub ($ctx) {
    $ctx->run( 'appimagetool', '--version' );
};
