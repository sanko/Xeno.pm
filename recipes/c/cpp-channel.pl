use v5.40;
use File::Spec ();
use Xeno::Recipe;
use Xeno::Util ();
name 'cpp-channel';
kind 'library';
homepage 'https://github.com/andreiavrammsd/cpp-channel';
description 'Thread-safe container for sharing data between threads';
license 'MIT';

# TODO: xmake declares kind library,headeronly.
add_urls 'https://github.com/andreiavrammsd/cpp-channel/archive/refs/tags/$(version).zip', 'https://github.com/andreiavrammsd/cpp-channel.git';
add_version 'v1.3.1' => '16b1b8d38ef78b35ec99bfb49ae2664181261f9319d1dd09d483d62feee80a2d';
add_version 'v0.8.3' => '095102dd7be6a2087206fc22ec2e32b4eb687f25f8d57d36355290ffb203e4d7';
add_version 'v0.8.2' => '36f234c40d59b90356d37b558a8918a86b128030ad5d42d8c6a627cfe81c8624';
on_install sub ($ctx) {
    Xeno::Util::copy_tree( File::Spec->catdir( $ctx->src_dir, 'include' ), File::Spec->catdir( $ctx->stage_dir, 'include' ) );
};
on_test sub ($ctx) {
    $ctx->check_cxxsnippets(
        <<'CPP',
#include <msd/channel.hpp>
void test() { msd::channel<int> chan; (void)chan; }
CPP
        cxxflags => [ '-std=c++11', '-I' . File::Spec->catdir( $ctx->stage_dir, 'include' ) ]
    );
};
