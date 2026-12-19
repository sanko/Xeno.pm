use v5.40;
use Xeno::Recipe;
name 'awk';
kind 'binary';
homepage 'https://github.com/onetrueawk/awk';
description 'One true awk';
license 'MIT-Lucent';
git_url 'https://github.com/onetrueawk/awk.git';
add_urls 'https://github.com/onetrueawk/awk/archive/refs/tags/$(version).tar.gz';
add_version '20251225' => '626d7d19f8e4ceae70f60e2e662291789e0f54ab86945317a3d5693c30f847a2';
add_tool_deps 'bison';
on_install sub ($ctx) {
    $ctx->run_in( $ctx->src_dir, 'bison', '-d', 'awkgram.y' );
    my $make = Xeno::Tool::Make->new->make_bin($ctx);
    $ctx->run_in( $ctx->src_dir, $make );
    my $bin = File::Spec->catdir( $ctx->stage_dir, 'bin' );
    make_path($bin);
    my $a = File::Spec->catfile( $ctx->src_dir, 'a.out' );
    copy( $a, File::Spec->catfile( $bin, 'awk' ) ) if -f $a;
    chmod 0755, File::Spec->catfile( $bin, 'awk' );
};
on_test sub ($ctx) {
    $ctx->run( 'awk', '--version' );
};
