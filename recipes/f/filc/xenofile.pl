use v5.40;
use File::Spec ();
use Xeno::Util ();
#
name 'filc';
kind 'toolchain';
homepage 'https://fil-c.org/';
description 'A memory safe implementation of the C and C++ programming languages.';
license 'LLVM';
#
add_urls 'https://github.com/pizlonator/fil-c/releases/download/v$(version)/filc-$(version)-linux-x86_64.tar.xz',
    when => { host => 'linux', host_arch => 'x64' };
#
add_versions(
    { when => { host => 'linux', host_arch => 'x64' } },
    '0.678' => '8c515f704b3ba524566847d78a8c324708a64d0eefadabb40094bc5130aa8995',
    '0.674' => 'a8ec349f383a49dacc09a9540643164c67081245e591c1e6823609653f2c9740'
);
#
add_tool_deps 'patchelf', when => { host => 'linux', host_arch => 'x64' };
#
on_check sub ($ctx) {
    unless ( $ctx->host_abi->is_plat('linux') && $ctx->host_abi->is_arch('x64') ) {
        die "package(filc): only supported on linux x86_64\n";
    }
};
#
on_load sub ($ctx) {
    $ctx->add_env( 'PATH', File::Spec->catdir( 'build', 'bin' ) );
};
#
on_install sub ($ctx) {
    my $stage = $ctx->stage_dir;
    Xeno::Util::copy_tree( $ctx->src_dir, $stage );
    #
    my $patchelf = $ctx->tool_bin('patchelf') // 'patchelf';
    my $pathx    = File::Spec->catdir( $stage, 'pizfix', 'lib64' ) . ':' . File::Spec->catdir( $stage, 'pizfix', 'lib' );
    for my $rel (
        'pizfix/lib/libc.so',          'pizfix/lib/libpizlo.so',
        'pizfix/lib/libc++.so.1.0',    'pizfix/lib/libc++abi.so.1.0',
        'pizfix/lib_test/libpizlo.so', 'pizfix/lib_test_gcverify/libpizlo.so',
        'pizfix/lib_gcverify/libpizlo.so'
    ) {
        my $target = File::Spec->catfile( $stage, split m{/}, $rel );
        $ctx->run( $patchelf, '--set-rpath', $pathx, $target ) if -e $target;
    }
    #
    my $dest = File::Spec->catdir( $stage, 'pizfix', 'os-include' );
    Xeno::Util::ensure_dir($dest);
    my sub safe_symlink ( $src, $dst_name ) {
        my $link = File::Spec->catfile( $dest, $dst_name );
        unlink $link if -l $link || -e $link;
        symlink $src, $link or die "Failed to symlink '$link' -> '$src': $!\n";
    }
    safe_symlink( '/usr/include/linux',                                                                              'linux' );
    safe_symlink( -e '/usr/include/x86_64-linux-gnu/asm' ? '/usr/include/x86_64-linux-gnu/asm' : '/usr/include/asm', 'asm' );
    safe_symlink( '/usr/include/asm-generic',                                                                        'asm-generic' );
    #
    $ctx->add_bin_dirs( File::Spec->catdir( $stage, 'build', 'bin' ) );
};
#
on_test sub ($ctx) {
    $ctx->run( 'filcc', '--version' );
};
