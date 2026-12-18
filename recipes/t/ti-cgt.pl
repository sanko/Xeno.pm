use v5.40;
use File::Spec ();
use Xeno::Recipe;
name 'ti-cgt';
kind 'toolchain';
homepage 'https://www.ti.com';
description 'TI CGT (code generate tool) are TI compilers for TI C2000 DSP, TI C6000 DSP, TI Arm board.';
add_version '8.3.13' => sub ($ctx) {
    my $os = $ctx->is_windows ? 'windows-x64' : 'linux-x64';
    return {
        url =>
            "https://dr-download.ti.com/software-development/ide-configuration-compiler-or-debugger/MD-vqU2jj6ibH/8.3.13/ti_cgt_c6000_8.3.13_${os}_installer.exe",
        sha256           => '48d6a56f447e6b44f18bdcb4d1338362ef2eda2e3d329f38b296c63b21964b91',
        strip_components => 0
    };
};
on_install sub ($ctx) {
    my @installer = glob( File::Spec->catfile( $ctx->src_dir, '*.exe' ) );
    push @installer, glob( File::Spec->catfile( $ctx->src_dir, '*.bin' ) );
    die "TI installer not found\n" unless @installer;
    chmod 0755, $installer[0] unless $ctx->is_windows;
    $ctx->run( $installer[0], '--mode', 'unattended', '--prefix', $ctx->build_dir );
    my $cgt_dir = File::Spec->catdir( $ctx->build_dir, 'ti-cgt-c6000_8.3.13' );
    for my $sub (qw[bin lib include]) {
        my $d = File::Spec->catdir( $cgt_dir, $sub );
        Xeno::Util::copy_tree( $d, File::Spec->catdir( $ctx->stage_dir, $sub ) ) if -d $d;
    }
};
on_test sub ($ctx) {
    $ctx->run( 'cl6x', '-h', 'Include' );
};
