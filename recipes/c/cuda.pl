use v5.40;
use File::Find ();
use File::Path qw[make_path];
use File::Spec ();
use Xeno::Recipe;
name 'cuda';
kind 'toolchain';
homepage 'https://developer.nvidia.com/cuda-zone/';
description 'CUDA is a parallel computing platform and programming model developed by NVIDIA.';
add_version '12.8.1' => sub ($ctx) {
    return {
        url              => 'https://developer.download.nvidia.com/compute/cuda/12.8.1_windows.exe',
        sha256           => '19392bbffd0ad4ee7cb295a181e87f682187f17653679c1c548c263b7e1cd9a6',
        strip_components => 0
    };
};
add_version '12.6.3' => sub ($ctx) {
    return {
        url              => 'https://developer.download.nvidia.com/compute/cuda/12.6.3_windows.exe',
        sha256           => 'd73e937c75aaa8114da3aff4eee96f9cae03d4b9d70a30b962ccf3c9b4d7a8e1',
        strip_components => 0
    };
};
add_tool_deps '7z', when => { plat => 'windows' };
on_load sub ($ctx) {
    $ctx->set_receipt_env( CUDA_PATH => '.' );
};
on_install sub ($ctx) {
    die "cuda recipe installer currently supports windows|x64\n" unless $ctx->is_windows && $ctx->is_arch('x64');
    my $z7      = $ctx->tool_bin('7z') // '7z';
    my @archive = glob( File::Spec->catfile( $ctx->src_dir, '*.exe' ) );
    die "CUDA installer executable not found\n" unless @archive;
    $ctx->run( $z7, 'x', '-y', "-o" . File::Spec->catdir( $ctx->build_dir, 'extracted' ), $archive[0] );
    my $ext_dir = File::Spec->catdir( $ctx->build_dir, 'extracted' );
    my @names   = qw[bin extras include lib libnvvp nvml nvvm compute-sanitizer];
    my @subdirs = grep { -d $_ } glob( File::Spec->catfile( $ext_dir, '*' ) );

    for my $n (@names) {
        my $dest = File::Spec->catdir( $ctx->stage_dir, $n );
        for my $sd (@subdirs) {
            File::Find::find(
                {   no_chdir => 1,
                    wanted   => sub {
                        return unless -d $_ && lc( ( File::Spec->splitpath($_) )[2] ) eq lc($n);
                        Xeno::Util::copy_tree( $_, $dest );
                    }
                },
                $sd
            );
        }
    }
};
on_test sub ($ctx) {
    $ctx->run( 'nvcc', '-V' ) unless $ctx->is_cross;
};
