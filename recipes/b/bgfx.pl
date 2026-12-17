use v5.40;
use File::Copy     qw[copy];
use File::Find     ();
use File::Path     qw[make_path remove_tree];
use File::Spec     ();
use Xeno::Fetch    ();
use Xeno::Recipe;
use Xeno::Tool::Make;
use Xeno::Util     ();
use Xeno::Version  ();

name        'bgfx';
homepage    'https://bkaradzic.github.io/bgfx/';
description 'Cross-platform, graphics API agnostic, "Bring Your Own Engine/Framework" style rendering library';
license     'BSD-2-Clause';
git_url     'https://github.com/bkaradzic/bgfx.git';

urls 'https://github.com/bkaradzic/bgfx.git';

version '9392' => '34deeda1094ade66bc48215d3a276e7cce547c0c';
version '8752' => '61c770b0f5f57cf10547107974099e604358bf69';
version '8674' => 'f42134876038027667ef7e47c9a612dca1051ef2';
version '8203' => '484a5f0c25b53584a6b7fce0702a6bb580072d81';
version '7816' => '5ecddbf4d51e2dda2a56ae8cafef4810e3a45d87';

my %RESOURCES = (
    '7816' => { bx => '51f25ba638b9cb35eb2ac078f842a4bed0746d56', bimg => '8355d36befc90c1db82fca8e54f38bfb7eeb3530' },
    '8203' => { bx => 'b9501348c596b68e5e655a8308df5c55f61ecd80', bimg => '663f724186e26caf46494e389ed82409106205fb' },
    '8674' => { bx => '67dfdf34f642a4a807b75eb600f82f4f04027963', bimg => '964a5b85483cdf59a30dc006e9bd8bbdde6cb2be' },
    '8752' => { bx => '0ec634e8fdf8c810f9911c686a8158088ae25379', bimg => '61a7e9ebe7e33c821cf80b0542dcf23088446f5b' },
    '9392' => { bx => '43bfe2940275ef7fa5bc362814883d5252715122', bimg => '3b4baab0128ac499c5c3bc37202781bf54084049' },
);

requires_tool 'genie';
requires      'libx11', when => { plat => 'linux' };

syslinks qw[user32 gdi32 psapi], when => { plat => 'windows' };
syslinks qw[GL pthread dl],      when => { plat => 'linux' };
frameworks qw[Metal QuartzCore Cocoa IOKit VideoToolbox CoreMedia CoreVideo],         when => { plat => 'macosx' };
frameworks qw[OpenGLES CoreGraphics Metal QuartzCore UIKit VideoToolbox CoreMedia CoreVideo], when => { plat => 'iphoneos' };

on_load sub ($ctx) {
    if ( $ctx->is_linux && $ctx->version eq '9392' && $ctx->is_arch(qw[a32 a64]) ) {
        die "package(bgfx == 9392): unsupported on linux arm\n";
    }
    my $suffix = $ctx->is_debug ? 'Debug' : 'Release';
    $ctx->add_libs( map { "$_$suffix" } qw[bgfx bimg bx] );
    $ctx->add_defines( 'BX_CONFIG_DEBUG=' . ( $ctx->is_debug ? '1' : '0' ) );
    if ( $ctx->is_windows ) {
        $ctx->add_cxxflags('/Zc:__cplusplus') if $ctx->is_msvc;
    }
};

my sub copy_matching ( $src_dir, $dst_dir, $pattern, $exclude_re = undef ) {
    return unless -d $src_dir;
    make_path($dst_dir);
    opendir my $dh, $src_dir or return;
    for my $f ( sort readdir $dh ) {
        next if $f eq '.' || $f eq '..';
        next if defined($exclude_re) && $f =~ $exclude_re;
        next unless $f =~ $pattern;
        my $sp = File::Spec->catfile( $src_dir, $f );
        next unless -f $sp;
        my $dp = File::Spec->catfile( $dst_dir, $f );
        copy( $sp, $dp ) or die "Failed copying '$sp' to '$dp': $!\n";
        chmod 0755, $dp if $^O ne 'MSWin32' && -x $sp;
    }
    closedir $dh;
}

build sub ($ctx) {
    my $ver     = $ctx->version;
    my $res     = $RESOURCES{$ver} // $RESOURCES{'9392'};
    my $fetcher = Xeno::Fetch->new;
    my $bxdir   = File::Spec->catdir( $ctx->build_dir, 'res', 'bx' );
    my $bimgdir = File::Spec->catdir( $ctx->build_dir, 'res', 'bimg' );
    $fetcher->checkout_git( 'https://github.com/bkaradzic/bx.git',   $bxdir,   ref => $res->{bx} );
    $fetcher->checkout_git( 'https://github.com/bkaradzic/bimg.git', $bimgdir, ref => $res->{bimg} );

    my $inc = File::Spec->catdir( $ctx->stage_dir, 'include' );
    my $lib = File::Spec->catdir( $ctx->stage_dir, 'lib' );
    my $bin = File::Spec->catdir( $ctx->stage_dir, 'bin' );
    make_path( $inc, $lib, $bin );

    Xeno::Util::copy_tree( File::Spec->catdir( $ctx->src_dir, 'include', 'bgfx' ), File::Spec->catdir( $inc, 'bgfx' ) );
    Xeno::Util::copy_tree( File::Spec->catdir( $bxdir,   'include' ), $inc );
    Xeno::Util::copy_tree( File::Spec->catdir( $bimgdir, 'include' ), $inc );
    $ctx->add_include_dirs($inc);
    if ( $ctx->is_windows ) {
        my $msvc_inc = File::Spec->catdir( $inc, 'compat', 'msvc' );
        $ctx->add_include_dirs($msvc_inc) if -d $msvc_inc;
    }

    my $genie = $ctx->tool_bin( 'genie', $ctx->host_abi->is_windows ? 'genie.exe' : 'genie' ) // 'genie';
    my @args;
    push @args, '--with-tools'      if $ctx->is_plat(qw[windows macosx linux]);
    push @args, '--with-shared-lib' if $ctx->is_shared;

    $ctx->set_env( BX_DIR   => $bxdir );
    $ctx->set_env( BIMG_DIR => $bimgdir );

    my $mode = $ctx->is_debug ? 'Debug' : 'Release';

    if ( $ctx->is_windows ) {
        if ( $ctx->is_arch('a64') ) {
            my $stdint = File::Spec->catfile( $ctx->src_dir, '3rdparty', 'glsl-optimizer', 'include', 'c99', 'stdint.h' );
            unlink $stdint if -f $stdint;
        }
        my $vs_ver = $ENV{VisualStudioVersion} ? ( split /\./, $ENV{VisualStudioVersion} )[0] : '2022';
        my $vs_tag = $vs_ver eq '17' ? '2022' : $vs_ver eq '16' ? '2019' : $vs_ver;
        push @args, "vs$vs_tag";
        $ctx->run_src( $genie, @args );

        my $vs_dir = File::Spec->catdir( $ctx->src_dir, '.build', 'projects', "vs$vs_tag" );
        my $sln    = -f File::Spec->catfile( $vs_dir, 'bgfx.sln' ) ? 'bgfx.sln' : 'bgfx.slnx';
        my $plat   = $ctx->is_arch('x64') ? 'x64' : $ctx->is_arch('a64') ? 'ARM64' : $ctx->is_arch('a32') ? 'ARM' : 'Win32';
        $ctx->run_in( $vs_dir, 'msbuild', "/p:Configuration=$mode", "/p:Platform=$plat", $sln );

        File::Find::find(
            {
                no_chdir => 1,
                wanted   => sub {
                    return unless -d $_ && $_ =~ /_vs\d+[/\\]bin\z/;
                    copy_matching( $_, $lib, qr/\.lib\z/i, qr/example/i );
                    copy_matching( $_, $lib, qr/\.dll\z/i );
                    copy_matching( $_, $bin, qr/\.exe\z/i );
                },
            },
            File::Spec->catdir( $ctx->src_dir, '.build' )
        );
    }
    else {
        my ( $target, $proj_dir, $cfg_arg );
        if ( $ctx->is_plat('macosx') ) {
            $target   = $ctx->is_arch('x64') ? 'osx-x64' : 'osx-arm64';
            $proj_dir = File::Spec->catdir( $ctx->src_dir, '.build', 'projects', "gmake-$target" );
            $cfg_arg  = 'config=' . lc($mode);
            push @args, "--gcc=$target", '--with-macos=15.0';
        }
        elsif ( $ctx->is_plat('iphoneos') ) {
            $target   = 'ios-arm64';
            $proj_dir = File::Spec->catdir( $ctx->src_dir, '.build', 'projects', "gmake-$target" );
            $cfg_arg  = 'config=' . lc($mode);
            push @args, "--gcc=$target";
        }
        else {
            $target   = 'linux' . ( $ctx->is_arch('x64') ? '64' : '32' ) . '_gcc';
            $proj_dir = File::Spec->catdir( $ctx->src_dir, '.build', 'projects', 'gmake-linux' );
            $cfg_arg  = 'config=' . lc($mode) . ( $ctx->is_arch('x64') ? '64' : '32' );
            push @args, '--gcc=linux-gcc';
        }
        push @args, 'gmake', '-j' . $ctx->jobs;

        if ( $ver =~ /\A\d+\z/ && $ver >= 9392 && $ctx->is_plat('iphoneos') ) {
            my $lua = File::Spec->catfile( $ctx->src_dir, 'scripts', 'bgfx.lua' );
            if ( -f $lua ) {
                my $t = Xeno::Util::read_bytes($lua);
                $t =~ s/\Qconfiguration { "osx*" }\E/configuration { "ios*" }\n\t\tbuildoptions { "-x objective-c++" }\n\tconfiguration { "osx*" }/g;
                Xeno::Util::write_bytes( $lua, $t );
            }
        }
        if ( $ver =~ /\A\d+\z/ && $ver >= 9392 && $ctx->is_plat(qw[macosx iphoneos]) ) {
            my $cc = File::Spec->catfile( $ctx->src_dir, qw[3rdparty dawn src tint lang core ir transform multiplanar_external_texture.cc] );
            if ( -f $cc ) {
                my $t = Xeno::Util::read_bytes($cc);
                $t =~ s/\Qusing MultiplanarTexture = tint::transform::multiplanar::MultiplanarTexture;\E/template <class... Ts>\noverloaded(Ts...) -> overloaded<Ts...>;\nusing MultiplanarTexture = tint::transform::multiplanar::MultiplanarTexture;/g;
                Xeno::Util::write_bytes( $cc, $t );
            }
        }

        $ctx->run_src( $genie, @args );
        my $gcc_proj = File::Spec->catdir( $ctx->src_dir, '.build', 'projects', 'gmake-linux-gcc' );
        $proj_dir = $gcc_proj if $ctx->is_linux && -d $gcc_proj;

        Xeno::Tool::Make->new->build( $ctx, [ '-C', $proj_dir, $cfg_arg ] );

        my $out_bin = File::Spec->catdir( $ctx->src_dir, '.build', $target, 'bin' );
        copy_matching( $out_bin, $lib, qr/\.a\z/, qr/example/i );
        copy_matching( $out_bin, $lib, qr/\.(?:so|dylib)\z/ );
        copy_matching( $out_bin, $bin, qr/\A[^.]+\z/ );
    }
};

test sub ($ctx) {
    my $ok = eval {
        $ctx->check_cxxsnippets(
            <<'CPP',
#include <bgfx/bgfx.h>
int main() {
    bgfx::Init init;
    bgfx::init(init);
    return 0;
}
CPP
            cxxflags => ( $ctx->is_msvc ? '/std:c++17' : '-std=c++17' ),
        );
        1;
    };
    return if $ok;
    $ctx->check_cxxsnippets(
        <<'CPP',
#include <bgfx/bgfx.h>
int main() {
    bgfx::init();
    return 0;
}
CPP
        cxxflags => ( $ctx->is_msvc ? '/std:c++17' : '-std=c++17' ),
    );
};
