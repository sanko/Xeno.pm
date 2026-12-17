use v5.40;
use File::Spec ();
use Xeno::Recipe;
name '7z';
kind 'binary';
homepage 'https://www.7-zip.org/';
description 'A file archiver with a high compression ratio.';
version '19.00' => sub ($ctx) {
    if ( $ctx->is_windows ) {
        my $suf = $ctx->is_arch(qw[x64 x86_64]) ? 'x64' : 'x86';
        return {
            url    => "https://github.com/xmake-mirror/7zip/releases/download/19.00/7z19.00-$suf.zip",
            sha256 => $ctx->is_arch(qw[x64 x86_64]) ? 'fc21cf510d70a69bfa8e5b0449fe0a054fb76e2f8bd568364821f319c8b1d86d' :
                'f84fab081a2d8a6b5868a2eaf01cd56017363fb24560259cea80567f8062334f',
            strip_components => 0
        };
    }
    return { git_url => 'https://github.com/xmake-mirror/7zip.git', ref => '21.02' };
};
build sub ($ctx) {
    if ( $ctx->is_windows ) {
        my $bin = File::Spec->catdir( $ctx->stage_dir, 'bin' );
        Xeno::Util::copy_tree( $ctx->src_dir, $bin );
    }
    else {
        my $makefile = File::Spec->catfile( $ctx->src_dir, 'CPP', '7zip', '7zip_gcc.mak' );
        if ( -f $makefile ) {
            my $txt = Xeno::Util::read_bytes($makefile);
            $txt =~ s/CFLAGS_WARN_WALL = -Wall -Werror -Wextra/CFLAGS_WARN_WALL = -Wall -Wextra/g;
            Xeno::Util::write_bytes( $makefile, $txt );
        }
        my $alone2 = File::Spec->catdir( $ctx->src_dir, 'CPP', '7zip', 'Bundles', 'Alone2' );
        $ctx->run_in( $alone2, 'make', '-j' . $ctx->jobs, '-f', 'makefile.gcc' );
        my $bin = File::Spec->catdir( $ctx->stage_dir, 'bin' );
        make_path($bin);
        my $zz = File::Spec->catfile( $alone2, '_o', '7zz' );
        copy( $zz, File::Spec->catfile( $bin, '7zz' ) ) if -f $zz;
        $ctx->run_in( $bin, 'ln', '-sf', '7zz', '7z' );
    }
};
test sub ($ctx) {
    $ctx->run( '7z', '--help' );
};
