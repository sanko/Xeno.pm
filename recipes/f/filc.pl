use v5.40;
use File::Spec ();
use Xeno::Recipe;
name 'filc';
kind 'toolchain';
homepage 'https://fil-c.org/';
description 'A memory safe implementation of the C and C++ programming languages.';
license 'LLVM';
version '0.678' => '8c515f704b3ba524566847d78a8c324708a64d0eefadabb40094bc5130aa8995';
version '0.674' => 'a8ec349f383a49dacc09a9540643164c67081245e591c1e6823609653f2c9740';
requires_tool 'patchelf';
build sub ($ctx) {
    die "filc only supports linux x86_64\n" unless $ctx->is_linux && $ctx->is_arch('x64');
    Xeno::Util::copy_tree( $ctx->src_dir, $ctx->stage_dir );
    my $pfix  = File::Spec->catdir( $ctx->stage_dir, 'pizfix' );
    my $pathx = File::Spec->catdir( $pfix,           'lib64' ) . ':' . File::Spec->catdir( $pfix, 'lib' );
    for my $so (qw[libc.so libpizlo.so libc++.so.1.0 libc++abi.so.1.0]) {
        my $target = File::Spec->catfile( $pfix, 'lib', $so );
        $ctx->run( 'patchelf', '--set-rpath', $pathx, $target ) if -f $target;
    }
    for my $sub (qw[lib lib_test lib_test_gcverify lib_gcverify]) {
        my $target = File::Spec->catfile( $pfix, $sub, 'libpizlo.so' );
        $ctx->run( 'patchelf', '--set-rpath', $pathx, $target ) if -f $target;
    }
    my $dest = File::Spec->catdir( $pfix, 'os-include' );
    make_path($dest);
    $ctx->run( 'ln', '-sf', '/usr/include/linux', File::Spec->catfile( $dest, 'linux' ) );
    my $asm = -d '/usr/include/x86_64-linux-gnu/asm' ? '/usr/include/x86_64-linux-gnu/asm' : '/usr/include/asm';
    $ctx->run( 'ln', '-sf', $asm,                       File::Spec->catfile( $dest, 'asm' ) );
    $ctx->run( 'ln', '-sf', '/usr/include/asm-generic', File::Spec->catfile( $dest, 'asm-generic' ) );
    $ctx->add_pathenv( 'PATH', 'build/bin' );
};
test sub ($ctx) {
    $ctx->run( 'filcc', '--version' );
};
