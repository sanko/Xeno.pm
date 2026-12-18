use v5.40;
use File::Find ();
use File::Spec ();
use Xeno::Recipe;
name 'gnu-rm';
kind 'toolchain';
homepage 'https://developer.arm.com/tools-and-software/open-source-software/developer-tools/gnu-toolchain/gnu-rm';
description 'GNU Arm Embedded Toolchain';
my %VERSION_MAP = (
    '2020.10' => '10-2020q4/gcc-arm-none-eabi-10-2020-q4-major',
    '2021.10' => '10.3-2021.10/gcc-arm-none-eabi-10.3-2021.10',
    '2024.12' => '14.2.rel1'
);
add_version '2024.12' => sub ($ctx) {
    my $sub = $VERSION_MAP{'2024.12'};
    if ( $ctx->is_windows ) {
        my $arch_part = $ctx->is_arch('x86') ? 'i686' : 'x86_64';
        return {
            url => "https://developer.arm.com/-/media/Files/downloads/gnu/$sub/binrel/arm-gnu-toolchain-$sub-mingw-w64-$arch_part-arm-none-eabi.zip",
            sha256 => $ctx->is_arch('x86') ? '6facb152ce431ba9a4517e939ea46f057380f8f1e56b62e8712b3f3b87d994e1' :
                'f074615953f76036e9a51b87f6577fdb4ed8e77d3322a6f68214e92e7859888f',
            strip_components => 1
        };
    }
    elsif ( $ctx->is_linux ) {
        my $arch_part = $ctx->is_arch('a64') ? 'aarch64' : 'x86_64';
        return {
            url    => "https://developer.arm.com/-/media/Files/downloads/gnu/$sub/binrel/arm-gnu-toolchain-$sub-$arch_part-arm-none-eabi.tar.xz",
            sha256 => $ctx->is_arch('a64') ? '87330bab085dd8749d4ed0ad633674b9dc48b237b61069e3b481abd364d0a684' :
                '62a63b981fe391a9cbad7ef51b17e49aeaa3e7b0d029b36ca1e9c3b2a9b78823',
            strip_components => 1
        };
    }
    elsif ( $ctx->is_plat('macosx') ) {
        my $arch_part = $ctx->is_arch('a64') ? 'darwin-arm64' : 'darwin-x86_64';
        return {
            url    => "https://developer.arm.com/-/media/Files/downloads/gnu/$sub/binrel/arm-gnu-toolchain-$sub-$arch_part-arm-none-eabi.tar.xz",
            sha256 => $ctx->is_arch('a64') ? 'c7c78ffab9bebfce91d99d3c24da6bf4b81c01e16cf551eb2ff9f25b9e0a3818' :
                '2d9e717dd4f7751d18936ae1365d25916534105ebcb7583039eff1092b824505',
            strip_components => 1
        };
    }
};
on_install sub ($ctx) {
    my $src = $ctx->src_dir;
    my $dst = $ctx->stage_dir;
    File::Find::find(
        {   no_chdir => 1,
            wanted   => sub {
                return if $_ eq '.' || $_ eq '..';
                my $rel = File::Spec->abs2rel( $_, $src );
                return if lc($rel) eq 'manifest.txt' || $rel =~ m{\bmanifest\.txt\z}i;
                if ( -d $_ ) {
                    make_path( File::Spec->catdir( $dst, $rel ) );
                }
                elsif ( -f $_ ) {
                    my $target = File::Spec->catfile( $dst, $rel );
                    Xeno::Util::ensure_parent_dir($target);
                    copy( $_, $target ) or die "Copy failed: $!\n";
                    chmod 0755, $target if $^O ne 'MSWin32' && -x $_;
                }
            }
        },
        $src
    );
};
on_test sub ($ctx) {
    my $gcc = 'arm-none-eabi-gcc' . ( $ctx->is_windows ? '.exe' : '' );
    $ctx->run( $gcc, '--version' );
};
