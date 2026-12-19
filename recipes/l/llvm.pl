use v5.40;
use Xeno::Recipe;
name 'llvm';
kind 'toolchain';
homepage 'https://llvm.org/';
description 'The LLVM Compiler Infrastructure';
driver 'cmake';
add_version '18.1.8' => sub ($ctx) {
    return { git_url => 'https://github.com/llvm/llvm-project.git', ref => 'llvmorg-18.1.8', subdir => 'llvm' };
};
add_tool_deps 'cmake';
add_tool_deps 'python@3.x';
add_deps 'zlib', 'libffi';
on_install sub ($ctx) {
    my @configs = ( '-DCMAKE_BUILD_TYPE=' . ( $ctx->is_debug ? 'Debug' : 'Release' ), '-DLLVM_ENABLE_PROJECTS=clang;lld' );
    $ctx->cmake_install( \@configs );
};
on_test sub ($ctx) {
    $ctx->run( 'llvm-config', '--version' ) unless $ctx->is_windows;
    $ctx->run( 'clang',       '--version' );
};
