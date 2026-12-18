use v5.40;
use File::Spec ();
use Xeno::Recipe;
name 'verilator';
kind 'toolchain';
homepage 'https://verilator.org';
description 'Verilator open-source SystemVerilog simulator and lint system';
license 'LGPL-3.0';
driver 'cmake';
add_urls 'https://github.com/verilator/verilator/archive/refs/tags/$(version).tar.gz';
add_version 'v5.054' => '18658731b46922ef660bcb650be0aa503d751e5c17eb9d4644fdfabb11835198';
add_tool_deps 'cmake';
add_deps qw[flex bison python@3.x];
on_install sub ($ctx) {
    my @configs = (
        '-DOBJCACHE_ENABLED=OFF',                                         '-DDEBUG_AND_RELEASE_AND_COVERAGE=OFF',
        '-DCMAKE_BUILD_TYPE=' . ( $ctx->is_debug ? 'Debug' : 'Release' ), '-DBUILD_SHARED_LIBS=' . ( $ctx->is_shared ? 'ON' : 'OFF' )
    );
    push @configs, '-DCMAKE_CXX_STANDARD=20' unless $ctx->is_linux;
    $ctx->cmake_install( \@configs );
    $ctx->set_receipt_env( VERILATOR_ROOT => '.' );
};
on_test sub ($ctx) {
    $ctx->run( 'verilator', '--version' );
};
