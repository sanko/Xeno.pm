use v5.40;
use File::Spec ();
use Xeno::Recipe;
use Xeno::Util ();
name 'bght';
kind 'library';
homepage 'https://owensgroup.github.io/BGHT/';
description 'BGHT: Better GPU Hash Tables';
license 'Apache-2.0';

# TODO: xmake declares kind library,headeronly (CUDA-oriented headers; test is presence-only).
add_urls 'https://github.com/owensgroup/BGHT.git';
add_version '2024.03.06' => 'fd58966b20f76c7cd1aa1bdae58e28f6e3a7d242';
on_install sub ($ctx) {
    Xeno::Util::copy_tree( File::Spec->catdir( $ctx->src_dir, 'include', 'bght' ), File::Spec->catdir( $ctx->stage_dir, 'include', 'bght' ) );
};
on_test sub ($ctx) {
    my $hdr = File::Spec->catfile( $ctx->stage_dir, 'include', 'bght', 'bcht.hpp' );
    die "missing $hdr\n" unless -f $hdr;
};
