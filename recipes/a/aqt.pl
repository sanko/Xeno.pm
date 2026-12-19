use v5.40;
use File::Spec ();
use Xeno::Recipe;
name 'aqt';
kind 'binary';
homepage 'https://github.com/miurahr/aqtinstall';
description 'aqt: Another (unofficial) Qt CLI Installer on multi-platforms';
license 'MIT';
add_version '3.3.0' => sub ($ctx) {
    if ( $ctx->is_windows ) {
        my $suf = $ctx->is_arch(qw[x64 x86_64]) ? 'aqt_x64.exe' : 'aqt_x86.exe';
        return {
            url              => "https://github.com/miurahr/aqtinstall/releases/download/v3.3.0/$suf",
            sha256           => '4f74d4c95c464d238d7e17ec2d9b7f22a7c333f0f5270a62584e2b47fc765150',
            strip_components => 0
        };
    }
    elsif ( $ctx->is_plat('macosx') ) {
        return {
            url              => 'https://github.com/miurahr/aqtinstall/releases/download/v3.3.0/aqt-macos',
            sha256           => 'fcc241c15ef6b9880b1ecb1f162fc9eca439f0628ae962eb20ba45dc279abe1a',
            strip_components => 0
        };
    }
    return {};
};
add_deps 'python@>=3.6', when => sub ($ctx) { !$ctx->is_windows && !$ctx->is_plat('macosx') };
add_tool_deps '7z', when => sub ($ctx) { !$ctx->is_windows && !$ctx->is_plat('macosx') };
on_install sub ($ctx) {
    my $bin = File::Spec->catdir( $ctx->stage_dir, 'bin' );
    make_path($bin);
    if ( $ctx->is_windows ) {
        my @exe = glob( File::Spec->catfile( $ctx->src_dir, '*.exe' ) );
        copy( $exe[0], File::Spec->catfile( $bin, 'aqt.exe' ) ) if @exe;
    }
    elsif ( $ctx->is_plat('macosx') ) {
        my @files = glob( File::Spec->catfile( $ctx->src_dir, '*' ) );
        copy( $files[0], File::Spec->catfile( $bin, 'aqt' ) ) if @files;
        chmod 0755, File::Spec->catfile( $bin, 'aqt' );
    }
    else {
        my $py = $ctx->tool_bin( 'python', 'python3' ) // 'python3';
        $ctx->run( $py, '-m', 'ensurepip' );
        $ctx->run( $py, '-m', 'pip', 'install', '--target', $ctx->stage_dir, 'aqtinstall' );
        my $pbin = File::Spec->catdir( $ctx->stage_dir, 'bin' );
        make_path($pbin);
    }
};
on_test sub ($ctx) {
    $ctx->run( 'aqt', '-h' );
};
