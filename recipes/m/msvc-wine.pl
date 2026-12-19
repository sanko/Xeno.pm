use v5.40;
use File::Spec ();
use Xeno::Recipe;
name 'msvc-wine';
kind 'toolchain';
homepage 'https://github.com/mstorsjo/msvc-wine';
description 'Scripts for setting up and running MSVC in Wine on Linux';
git_url 'https://github.com/mstorsjo/msvc-wine.git';
add_urls 'https://github.com/mstorsjo/msvc-wine.git';
add_version '2025.03.02' => '44dc13b5e62ecc2373fbe7e4727a525001f403f4';
on_install sub ($ctx) {
    my $bin = File::Spec->catdir( $ctx->stage_dir, 'bin' );
    Xeno::Util::copy_tree( $ctx->src_dir, $bin );
};
on_test sub ($ctx) {
    die "msvc-wine test requires vsdownload.py\n" unless -f File::Spec->catfile( $ctx->stage_dir, 'bin', 'vsdownload.py' );
};
