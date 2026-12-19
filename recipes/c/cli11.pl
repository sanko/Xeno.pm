use v5.40;
use File::Spec ();
use Xeno::Recipe;
use Xeno::Util ();
name 'cli11';
kind 'library';
homepage 'https://github.com/CLIUtils/CLI11';
description 'CLI11 is a command line parser for C++11 and beyond that provides a rich feature set with a simple and intuitive interface.';
license 'BSD';

# TODO: xmake declares kind library,headeronly and add_configs(cmake=true) to install via CMake.
# TODO: package:add("syslinks","shell32") on windows/mingw; ext/pkgsources not modeled.
add_urls 'https://github.com/CLIUtils/CLI11/archive/refs/tags/$(version).tar.gz', 'https://github.com/CLIUtils/CLI11.git';
add_version 'v2.7.2' => '46eef3101da70852ec7af026e09d485ccee81813331c8c6052d39344443b83da';
add_version 'v2.6.2' => 'c6ea6b2e5608b3ea8617999bd5f47420c71b2ebdb8dc4767c1034d1da5785711';
add_version 'v2.6.1' => '377691f3fac2b340f12a2f79f523c780564578ba3d6eaf5238e9f35895d5ba95';
add_version 'v2.5.0' => '17e02b4cddc2fa348e5dbdbb582c59a3486fa2b2433e70a0c3bacb871334fd55';
add_version 'v2.4.2' => 'f2d893a65c3b1324c50d4e682c0cdc021dd0477ae2c048544f39eed6654b699a';
add_version 'v2.4.1' => '73b7ec52261ce8fe980a29df6b4ceb66243bb0b779451dbd3d014cfec9fdbb58';
add_version 'v2.3.2' => 'aac0ab42108131ac5d3344a9db0fdf25c4db652296641955720a4fbe52334e22';
add_version 'v2.2.0' => 'd60440dc4d43255f872d174e416705f56ba40589f6eb07727f76376fb8378fd6';
add_configs cmake => { type => 'bool', default => true, description => 'Use cmake build system (TODO: currently ignored; header copy install used)' };
add_syslinks 'shell32', when => { plat => [qw(windows mingw)] };
on_install sub ($ctx) {

    # TODO: when config(cmake)=true, install via CMake (BUILD_TESTING/EXAMPLES/INSTALL flags).
    Xeno::Util::copy_tree( File::Spec->catdir( $ctx->src_dir, 'include' ), File::Spec->catdir( $ctx->stage_dir, 'include' ) );
};
on_test sub ($ctx) {
    $ctx->check_cxxsnippets(
        <<'CPP',
#include <CLI/CLI.hpp>
void test() {
    CLI::App app{"Test", "test"};
    (void)app;
}
CPP
        cxxflags => [ '-std=c++11', '-I' . File::Spec->catdir( $ctx->stage_dir, 'include' ) ]
    );
};
