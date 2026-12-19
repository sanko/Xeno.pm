use v5.40;
use File::Spec ();
use Xeno::Recipe;
name 'ifort';
kind 'toolchain';
homepage 'https://www.intel.com/content/www/us/en/developer/tools/oneapi/fortran-compiler.html';
description 'The Fortran Compiler provided by Intel';
add_version '2021.4.0+3224' => sub ($ctx) {
    ( my $v = $ctx->version ) =~ s/\+/\./g;
    if ( $ctx->is_linux ) {
        return {
            url              => "https://registrationcenter-download.intel.com/akdlm/irc_nas/18210/l_fortran-compiler_p_$v.sh",
            sha256           => '7fef4c98a86db04061634a462e8e4743d9a073f805c191db2a83ee161cea5313',
            strip_components => 0
        };
    }
    elsif ( $ctx->is_windows ) {
        return {
            url              => "https://registrationcenter-download.intel.com/akdlm/irc_nas/18215/w_fortran-compiler_p_$v.exe",
            sha256           => '942e2f466ec70198a6137a60e3a96880a09cddce3a4a89c449dce20cad5d7a5a',
            strip_components => 0
        };
    }
    elsif ( $ctx->is_plat('macosx') ) {
        return {
            url              => "https://registrationcenter-download.intel.com/akdlm/irc_nas/18341/m_HPCKit_p_${v}_offline.dmg",
            sha256           => 'c215cc7be7530fe0a60f4bda43923226d41f88a296134852252076a740a205c0',
            strip_components => 0
        };
    }
};
on_load sub ($ctx) {
    my $arch    = $ctx->is_arch('x64') ? 'intel64' : 'ia32';
    my $v_short = '2021.4.0';                                  # short version tier for Intel directory layout
    my $bindir  = File::Spec->catdir( 'compiler', $v_short, 'linux', 'compiler', 'bin', $arch );
    my $libdir  = File::Spec->catdir( 'compiler', $v_short, 'linux', 'compiler', 'lib', $arch );
    $ctx->add_pathenv( 'PATH',            $bindir );
    $ctx->add_pathenv( 'LD_LIBRARY_PATH', $libdir );
    $ctx->set_receipt_env( PATH => [$bindir], LD_LIBRARY_PATH => [$libdir] );
};
on_install sub ($ctx) {
    my $homedir = File::Spec->catdir( $ctx->build_dir, 'home' );
    make_path($homedir);
    $ctx->set_env( HOME => $homedir );
    if ( $ctx->is_linux ) {
        my @installer = glob( File::Spec->catfile( $ctx->src_dir, '*.sh' ) );
        die "Intel installer script not found\n" unless @installer;
        chmod 0755, $installer[0];
        $ctx->run( $installer[0], '-a', '-s', '--eula', 'accept', '--install-dir', $ctx->stage_dir );
    }
    elsif ( $ctx->is_windows ) {
        my @installer = glob( File::Spec->catfile( $ctx->src_dir, '*.exe' ) );
        die "Intel installer executable not found\n" unless @installer;
        $ctx->run( $installer[0], '-a', '-s', '--eula', 'accept', '-p=NEED_VS2017_INTEGRATION=0', '--install-dir', $ctx->stage_dir );
    }
    elsif ( $ctx->is_plat('macosx') ) {
        my @dmg = glob( File::Spec->catfile( $ctx->src_dir, '*.dmg' ) );
        die "Intel DMG container not found\n" unless @dmg;
        my ($mount) = split /\r?\n/, scalar qx(hdiutil attach "$dmg[0]" | grep Volumes);
        $mount =~ s/\A.*\/Volumes\//\/Volumes\//;
        $mount = trim($mount);
        die "Failed to mount Intel HPCKit DMG\n" unless -d $mount;
        my $app = File::Spec->catdir( $mount, 'bootstrapper.app', 'Contents', 'MacOS', 'install.sh' );
        if ( -f $app ) {
            $ctx->run( 'sh', $app, '-s', '--eula', 'accept', '--install-dir', $ctx->stage_dir );
        }
        qx(hdiutil detach "$mount" >/dev/null 2>&1);
    }
};
on_test sub ($ctx) {
    $ctx->run( 'ifort', '--version' );
};
