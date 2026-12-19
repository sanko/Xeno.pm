use v5.40;
use Xeno::Recipe;
name 'mingw-w64';
kind 'toolchain';
homepage 'https://sourceforge.net/projects/mingw-w64/';
description
    'The mingw-w64 project is a complete runtime environment for gcc to support binaries native to Windows 64-bit and 32-bit operating systems.';
add_version '15.2.0' => sub ($ctx) {
    my $is_x86 = $ctx->is_arch('x86');
    my $fn     = $is_x86 ? '15.2.0-rt_v13-rev0/i686-15.2.0-release-posix-dwarf-ucrt-rt_v13-rev0' :
        '15.2.0-rt_v13-rev0/x86_64-15.2.0-release-posix-seh-ucrt-rt_v13-rev0';
    return {
        url    => "https://github.com/niXman/mingw-builds-binaries/releases/download/15.2.0.7z",    # or sourceforge mirror
        sha256 => $is_x86 ? '8559c1e27c48f139400b4d7da848ca30a7bdb9f1fbe06e241b1b53baa6149d2a' :
            '05b3361a3a3e20a5789db37fc2bb6a70d0b02e4667b5a31d9a6672ea40d22c69',
        strip_components => 1,
        format           => '7z'
    };
};
add_tool_deps '7z', when => { plat => 'windows' };
on_install sub ($ctx) {
    Xeno::Util::copy_tree( $ctx->src_dir, $ctx->stage_dir );
};
on_test sub ($ctx) {
    $ctx->run( 'gcc',      '-v' );
    $ctx->run( 'gfortran', '-v' );
};
