use v5.40;
use Xeno::Recipe;
name 'llvm';
kind 'toolchain';
homepage 'https://llvm.org/';
description 'The LLVM Compiler Infrastructure';
driver 'cmake';
version '18.1.8' => sub ($ctx) {
    return { git_url => 'https://github.com/llvm/llvm-project.git', ref => 'llvmorg-18.1.8', subdir => 'llvm' };
};
requires_tool 'cmake';
requires_tool 'python@3.x';
requires 'zlib', 'libffi';
build sub ($ctx) {
    my @configs = ( '-DCMAKE_BUILD_TYPE=' . ( $ctx->is_debug ? 'Debug' : 'Release' ), '-DLLVM_ENABLE_PROJECTS=clang;lld' );
    $ctx->cmake_install( \@configs );
};
test sub ($ctx) {
    $ctx->run( 'llvm-config', '--version' ) unless $ctx->is_windows;
    $ctx->run( 'clang',       '--version' );
};
