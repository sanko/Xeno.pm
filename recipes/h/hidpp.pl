use v5.40;
use Xeno::Recipe;
name 'hidpp';
homepage 'https://github.com/sekzerd/hidpp';
description 'A modern C++20 USB HID library for Windows, Linux and macOS';
license 'BSD-3-Clause';
git_url 'https://github.com/sekzerd/hidpp.git';
add_urls( archive => 'https://github.com/sekzerd/hidpp/archive/refs/tags/$(version).tar.gz', github => 'https://github.com/sekzerd/hidpp.git' );
add_version 'v1.0.0' => 'f9f3f7b3e60e3c55e70f77a3f03de3e57360b1db956dc2c6befdf5616f4e9e1e';
add_tool_deps 'xmake';
add_syslinks qw[setupapi hid cfgmgr32 advapi32], when => { plat => [qw(windows mingw msys)] };
add_syslinks 'pthread',                          when => { plat => 'linux' };
add_frameworks qw[IOKit CoreFoundation], when => { plat => 'macosx' };
on_install sub ($ctx) {
    my $xmake = $ctx->tool_bin('xmake') // 'xmake';
    $ctx->set_env( XMAKE_ROOT => 'y' );
    $ctx->run_src(
        $xmake, 'f', '-y', '-p', $ctx->abi->xrepo_plat, '-a', $ctx->abi->xrepo_arch, '-m', ( $ctx->is_debug ? 'debug' : 'release' ),
        '-k', ( $ctx->is_shared ? 'shared' : 'static' ),
        '--tests=n', '--examples=n'
    );
    $ctx->run_src( $xmake, 'build',   '-y', '-j', $ctx->jobs );
    $ctx->run_src( $xmake, 'install', '-y', '-o', $ctx->stage_dir );
};
on_test sub ($ctx) {
    $ctx->check_cxxsnippets(
        <<'CPP',
#include <hidpp/hidpp.hpp>
int main() {
    auto devices = hidpp::enumerate();
    (void)devices;
    return 0;
}
CPP
        cxxflags => ( $ctx->is_msvc ? '/std:c++20' : '-std=c++20' )
    );
};
