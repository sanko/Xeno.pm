use v5.40;
use File::Spec    ();
use Xeno::Util    ();
use Xeno::Version ();
name 'ndk';
kind 'toolchain';
homepage 'https://developer.android.com/ndk';
description 'Android NDK toolchain.';
add_urls 'https://dl.google.com/android/repository/android-ndk-$(version).zip',
    when    => { host => [ 'windows', 'linux', 'macosx' ] },
    version => sub ( $ver, $ctx ) {
    my $pv    = Xeno::Version->parse($ver);
    my @core  = $pv->core;
    my $major = $core[0][0] // 0;
    my $minor = $core[1]                       ? $core[1][0]        : 0;
    my $m_ch  = $minor > 0                     ? chr( 97 + $minor ) : '';
    my $suf   = $major < 23                    ? '-x86_64'          : '';
    my $host  = $ctx->host_abi->os eq 'macosx' ? 'darwin'           : $ctx->host_abi->os;
    return "r${major}${m_ch}-${host}${suf}";
    };
add_versionfiles 'versions/windows.txt', when => { host => 'windows' };
add_versionfiles 'versions/linux.txt',   when => { host => 'linux' };
add_versionfiles 'versions/macosx.txt',  when => { host => 'macosx' };
on_load sub ($ctx) {
    $ctx->mark_as_pathenv( 'ANDROID_NDK_ROOT', 'ANDROID_NDK_HOME' );
    $ctx->add_env( 'ANDROID_NDK_ROOT', '.' );
    $ctx->add_env( 'ANDROID_NDK_HOME', '.' );
};
on_check sub ($ctx) {
    my $h = $ctx->host_abi;
    my $ok_host
        = ( ( $h->is_plat('windows') || $h->is_plat('msys') ) && $h->is_arch('x64') ) ||
        ( $h->is_plat('linux') && $h->is_arch('x64') ) ||
        $h->is_plat('macosx');
    die "package(ndk): unsupported host '" . $h->abi_key('binary') . "'\n" unless $ok_host;
    if ( $h->is_plat('macosx') && $h->is_arch('a64') && Xeno::Version::compare( $ctx->version, '23.0' ) <= 0 ) {
        die "package(ndk <=23.0): unsupported architecture, please increase the NDK version.\n";
    }
};
on_install sub ($ctx) {
    my $stage = $ctx->stage_dir;
    Xeno::Util::copy_tree( $ctx->src_dir, $stage );
    my $host = $ctx->host_abi->os eq 'macosx' ? 'darwin' : $ctx->host_abi->os;
    my $tbin = File::Spec->catdir( $stage, 'toolchains', 'llvm', 'prebuilt', "$host-x86_64", 'bin' );
    $ctx->add_bin_dirs($tbin) if -d $tbin;
};
on_test sub ($ctx) {
    my $host  = $ctx->host_abi->os eq 'macosx' ? 'darwin' : $ctx->host_abi->os;
    my $clang = File::Spec->catfile( $ctx->stage_dir, 'toolchains', 'llvm', 'prebuilt', "$host-x86_64", 'bin', 'clang' );
    $clang .= '.exe' if $ctx->host_abi->is_windows && !-f $clang && -f "$clang.exe";
    $ctx->run( $clang, '--version' );
};
