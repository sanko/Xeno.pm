use v5.40;
use File::Spec ();
use Xeno::Recipe;
use Xeno::Util ();
name 'cpp-async';
kind 'library';
homepage 'https://github.com/microsoft/cpp-async';
description 'Support types and functions for C++20 coroutines';
license 'MIT';

# TODO: xmake declares kind library,headeronly and on_check requires <coroutine> with C++20.
add_urls 'https://github.com/microsoft/cpp-async/archive/refs/tags/$(version).tar.gz', 'https://github.com/microsoft/cpp-async.git';
add_version 'v1.2.0' => '1f681a45fe73b8fa8b1aabcf980d2a2158d165224fe96893344fe3a5124b1baf';
add_version 'v1.1.0' => '168681dfd999b7546d623f20d18072ce280502cf0bf3a829c2aec58741062a23';
on_install sub ($ctx) {
    Xeno::Util::copy_tree( File::Spec->catdir( $ctx->src_dir, 'include', 'async' ), File::Spec->catdir( $ctx->stage_dir, 'include', 'async' ) );
};
on_test sub ($ctx) {
    $ctx->check_cxxsnippets(
        <<'CPP',
#include <async/task.h>
#include <coroutine>
inline async::task<void> do_async() { co_return; }
void test() { (void)do_async; }
CPP
        cxxflags => [ '-std=c++20', '-I' . File::Spec->catdir( $ctx->stage_dir, 'include' ) ]
    );
};
