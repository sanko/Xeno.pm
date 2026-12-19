use v5.40;
use File::Spec ();
use Xeno::Recipe;
name 'w64devkit';
kind 'toolchain';
homepage 'https://github.com/skeeto/w64devkit';
description 'Portable C and C++ Development Kit for x64 (and x86) Windows';
license 'Unlicense';
add_urls 'https://github.com/skeeto/w64devkit/releases/download/v$(version)/w64devkit-x64-$(version).7z.exe';
add_version '2.3.0' => '7afcd52a57dc5fdb2ebc524f0645f3dda7f67cd287f836b0cee1fe855d76a81e';
add_tool_deps '7z', when => { plat => 'windows' };
on_install sub ($ctx) {
    die "w64devkit requires windows\n" unless $ctx->is_windows;
    my $z7  = $ctx->tool_bin('7z') // '7z';
    my @exe = glob( File::Spec->catfile( $ctx->src_dir, '*.exe' ) );
    die "w64devkit archive not found\n" unless @exe;
    $ctx->run( $z7, 'x', $exe[0], "-o" . $ctx->build_dir );
    my $extracted = File::Spec->catdir( $ctx->build_dir, 'w64devkit' );
    Xeno::Util::copy_tree( $extracted, $ctx->stage_dir ) if -d $extracted;
};
on_test sub ($ctx) {
    $ctx->run( File::Spec->catfile( $ctx->stage_dir, 'bin', 'x86_64-w64-mingw32-gcc.exe' ), '--version' );
};
