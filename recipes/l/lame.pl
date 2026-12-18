use v5.40;
use File::Copy qw[copy];
use File::Glob qw[bsd_glob];
use File::Path qw[make_path];
use File::Spec ();
use Xeno::Recipe;
use Xeno::Tool::Make;
use Xeno::Util ();
name 'lame';
homepage 'https://lame.sourceforge.io/';
description 'High quality MPEG Audio Layer III (MP3) encoder';
license 'LGPL-2.0-or-later';
add_urls 'https://downloads.sourceforge.net/project/lame/lame/$(version)/lame-$(version).tar.gz';
add_version '3.100' => 'ddfe36cab873794038ae2c1210557ad34857a4b6bdc515785d1da9e175b1da1e';
add_tool_deps 'nasm';
my sub replace_in_file ( $path, $old, $new, $is_regex = false ) {
    return unless -f $path;
    my $txt = Xeno::Util::read_bytes($path);
    if ($is_regex) {
        $txt =~ s/$old/$new/g;
    }
    else {
        $txt =~ s/\Q$old\E/$new/g;
    }
    Xeno::Util::write_bytes( $path, $txt );
}
on_install sub ($ctx) {
    my $src = $ctx->src_dir;
    if ( $ctx->is_windows && $ctx->is_msvc ) {
        my $mf = File::Spec->catfile( $src, 'Makefile.MSVC' );
        replace_in_file( $mf, 'CC_OPTS = $(CC_OPTS) /MT',       '' );
        replace_in_file( $mf, ' /GL',                           '' );
        replace_in_file( $mf, ' /LTCG',                         '' );
        replace_in_file( $mf, 'ADDL_OBJ = bufferoverflowU.lib', '' );
        copy( File::Spec->catfile( $src, 'configMS.h' ), File::Spec->catfile( $src, 'config.h' ) ) or die "Failed copying configMS.h: $!\n";
        replace_in_file( $mf, qr/nasmw/, 'nasm', true );
        my @configs = ( '-f', 'Makefile.MSVC', 'comp=msvc' );

        if ( $ctx->is_arch('x86') ) {
            push @configs, 'asm=yes';
        }
        elsif ( $ctx->is_arch('x64') ) {
            replace_in_file( $mf, 'MACHINE = /machine:I386', 'MACHINE =/machine:X64' );
            push @configs, 'MSVCVER=Win64', 'asm=yes';
        }
        elsif ( $ctx->is_arch('a64') ) {
            replace_in_file( $mf, 'MACHINE = /machine:I386', 'MACHINE =/machine:ARM64' );
            push @configs, 'MSVCVER=Win64';
        }
        else {
            push @configs, 'asm=yes';
        }
        Xeno::Tool::Make->new->build( $ctx, \@configs );
        my $lib = File::Spec->catdir( $ctx->stage_dir, 'lib' );
        my $bin = File::Spec->catdir( $ctx->stage_dir, 'bin' );
        my $inc = File::Spec->catdir( $ctx->stage_dir, 'include', 'lame' );
        make_path( $lib, $bin, $inc );
        for my $f ( bsd_glob( File::Spec->catfile( $src, 'output', '*.lib' ) ) ) {
            my $base = ( File::Spec->splitpath($f) )[2];
            copy( $f, File::Spec->catfile( $lib, $base ) ) or die $!;
        }
        for my $f ( bsd_glob( File::Spec->catfile( $src, 'output', '*.exe' ) ) ) {
            my $base = ( File::Spec->splitpath($f) )[2];
            copy( $f, File::Spec->catfile( $bin, $base ) ) or die $!;
        }
        for my $f ( bsd_glob( File::Spec->catfile( $src, 'include', '*.h' ) ) ) {
            my $base = ( File::Spec->splitpath($f) )[2];
            copy( $f, File::Spec->catfile( $inc, $base ) ) or die $!;
        }
    }
    else {
        # Fix undefined symbol error _lame_init_old
        replace_in_file( File::Spec->catfile( $src, 'include', 'libmp3lame.sym' ), "lame_init_old\n", '' );
        $ctx->autotools_install( ['--enable-nasm'] );
    }
};
on_test sub ($ctx) {
    $ctx->check_csnippets(<<'C');
#include <lame/lame.h>
int main(void) {
    void *fn = (void *)&lame_encode_buffer;
    return fn ? 0 : 1;
}
C
};
