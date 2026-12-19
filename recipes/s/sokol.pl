use v5.40;
use File::Copy qw[copy];
use File::Glob qw[bsd_glob];
use File::Path qw[make_path];
use File::Spec ();
use Xeno::Recipe;
name 'sokol';
kind 'header_only';
homepage 'https://github.com/floooh/sokol';
description 'Simple STB-style cross-platform libraries for C and C++, written in C.';
license 'zlib';
git_url 'https://github.com/floooh/sokol.git';
add_urls 'https://github.com/floooh/sokol.git';
add_version '2026.09.14' => '5ee4b0b381e747884fdcf50c062369afc66c4f54';
add_version '2025.03.20' => '5c97c9ad38210b87581ac333ba060ab51d17c35e';
add_version '2024.12.08' => 'a94f66a4823cabe63374c93c502331e83642b70f';
add_version '2024.07.10' => '7b20c1936229370277d1c61bde950bce194de584';
add_version '2023.01.27' => 'dc6814bdecd277366a650b6b0b744b52bb9131e5';
add_version '2022.02.10' => 'e8931e4399a0eb4bf026120d7bdb89825815af9e';
on_install sub ($ctx) {
    my $inc  = File::Spec->catdir( $ctx->stage_dir, 'include' );
    my $uinc = File::Spec->catdir( $inc,            'util' );
    make_path( $inc, $uinc );
    for my $h ( bsd_glob( File::Spec->catfile( $ctx->src_dir, '*.h' ) ) ) {
        my $base = ( File::Spec->splitpath($h) )[2];
        copy( $h, File::Spec->catfile( $inc, $base ) ) or die "Failed copying '$h': $!\n";
    }
    for my $h ( bsd_glob( File::Spec->catfile( $ctx->src_dir, 'util', '*.h' ) ) ) {
        my $base = ( File::Spec->splitpath($h) )[2];
        copy( $h, File::Spec->catfile( $uinc, $base ) ) or die "Failed copying '$h': $!\n";
    }
};
on_test sub ($ctx) {
    $ctx->check_csnippets(<<'C');
#define SOKOL_IMPL
#include <sokol_args.h>
int main(void) {
    sargs_desc desc = {0};
    sargs_setup(&desc);
    sargs_shutdown();
    return 0;
}
C
};
