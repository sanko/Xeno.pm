use v5.40;
use File::Copy qw(copy);
use File::Path qw(make_path);
use File::Spec ();
use Xeno::Recipe;
name 'base-n';
kind 'library';
homepage 'https://github.com/azawadzki/base-n';
description 'A small, single-header library which provides standard Base16, Base32, Base64, and custom Base-N encoding support.';
license 'MIT';

# TODO: xmake declares kind library,headeronly.
add_urls 'https://github.com/azawadzki/base-n.git';
add_version '2020.05.28' => '7573e77c0b9b0e8a5fb63d96dbde212c921993b4';
on_install sub ($ctx) {
    my $inc = File::Spec->catdir( $ctx->stage_dir, 'include' );
    make_path($inc);
    copy( File::Spec->catfile( $ctx->src_dir, 'include', 'basen.hpp' ), File::Spec->catfile( $inc, 'basen.hpp' ) ) or die "copy basen.hpp failed: $!";
};
on_test sub ($ctx) {
    $ctx->check_cxxsnippets(
        <<'CPP',
#include <string>
#include <iostream>
#include <basen.hpp>
void test () {
    std::string in = "test";
    std::string encoded;
    bn::encode_b64(in.begin(), in.end(), back_inserter(encoded));
    std::cout << encoded << std::endl;
}
CPP
        cxxflags => [ '-std=c++11', '-I' . File::Spec->catdir( $ctx->stage_dir, 'include' ) ]
    );
};
