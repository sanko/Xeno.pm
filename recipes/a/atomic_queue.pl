use v5.40;
use File::Spec ();
use Xeno::Recipe;
use Xeno::Util ();
name 'atomic_queue';
kind 'library';
homepage 'https://github.com/max0x7ba/atomic_queue';
description 'C++ lockless queue.';
license 'MIT';

# TODO: xmake declares kind library,headeronly.
add_urls 'https://github.com/max0x7ba/atomic_queue/archive/refs/tags/$(version).tar.gz', 'https://github.com/max0x7ba/atomic_queue.git';
add_version 'v1.9.4' => 'fecfa9ca12fc203e40fd967c2bfa8033f77d0bde0e3b21c8ca5f5f9eeeabe022';
add_version 'v1.9.2' => '7c3606f23cea69d39c3872996ffb83587bd4ab08da3c0c4c45aba7aa15eea9f8';
add_version 'v1.9.1' => 'f488e320a028428d8e7f908ca8e4fdf948431d5a26273b8a25f288246f8ae374';
add_version 'v1.7.1' => '6eeff578f8b0499717bf890d90e2c58106ac2b8076084b73f2183a631742b4ab';
add_version 'v1.6.9' => '6d2fc922c3e0325c9ab000832d59a860ae3b6f7f319b645148455c4bef7b52a9';
add_version 'v1.6.5' => '0257efe6781637091ff7f11d836cff4a8e0b5ea22c943fa70e00e83d83360583';
add_version 'v1.6.4' => 'e9c3ae4b850dc6503ee484748701f06f3737ad177c5cb31030f74e3fef40e282';
add_version 'v1.6.3' => '0ad6e0203d90367f6a4e496449dfd9ad65b80168fadafef4eac08820c6bda79c';
add_version 'v1.5'   => '599b76a0222e7b54118d6f0fb686845c9d323107f2de76b3f68292b057e5a99f';
on_install sub ($ctx) {
    Xeno::Util::copy_tree( File::Spec->catdir( $ctx->src_dir, 'include', 'atomic_queue' ),
        File::Spec->catdir( $ctx->stage_dir, 'include', 'atomic_queue' ) );
};
on_test sub ($ctx) {
    $ctx->check_cxxsnippets(
        <<'CPP',
#include <atomic_queue/atomic_queue.h>
void test() {
    atomic_queue::AtomicQueue<unsigned, 1024> q{};
    q.try_push(10u);
}
CPP
        cxxflags => [ '-std=c++14', '-I' . File::Spec->catdir( $ctx->stage_dir, 'include' ) ]
    );
};
