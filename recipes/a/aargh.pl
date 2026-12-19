use v5.40;
use File::Copy qw(copy);
use File::Path qw(make_path);
use File::Spec ();
use Xeno::Recipe;
name 'aargh';
kind 'library';
homepage 'https://github.com/ilyabrin/aargh';
description 'Single-header command-line argument parser for C99 (argh.h)';
license 'MIT';

# TODO: xmake declares kind library,headeronly (no separate headeronly kind in Xeno).
add_urls 'https://github.com/ilyabrin/aargh/archive/refs/tags/v$(version).tar.gz', 'https://github.com/ilyabrin/aargh.git';
add_version '1.12.0' => '4dacf104603880488be5a231fe5aa0b6d90da6d6c3893990d388a77c9cb3c4f5';
add_version '1.9.0'  => 'f7161aab3c73e07b7db354c40af24e299ab5681cedd4fef54cecd72ba9ee9e7f';
on_install sub ($ctx) {
    my $dst = File::Spec->catdir( $ctx->stage_dir, 'include', 'aargh' );
    make_path($dst);
    copy( File::Spec->catfile( $ctx->src_dir, 'argh.h' ), File::Spec->catfile( $dst, 'argh.h' ) ) or die "copy argh.h failed: $!";
};
on_test sub ($ctx) {
    $ctx->check_csnippets(
        <<'C',
#define ARGH_IMPLEMENTATION
#include <argh.h>
void test(int argc, char **argv) {
    int jobs = 1;
    argh_parser p;
    argh_init(&p, "test", NULL);
    argh_int(&p, 'j', "jobs", &jobs, "Parallel jobs");
    argh_parse(&p, argc, argv);
}
C
        cflags => '-I' . File::Spec->catdir( $ctx->stage_dir, 'include', 'aargh' )
    );
};
