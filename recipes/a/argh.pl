use v5.40;
use File::Copy qw(copy);
use File::Path qw(make_path);
use File::Spec ();
use Xeno::Recipe;
name 'argh';
kind 'library';
homepage 'https://github.com/adishavit/argh';
description 'Argh! A minimalist argument handler.';
license 'BSD-3-Clause';

# TODO: xmake declares kind library,headeronly.
add_urls 'https://github.com/adishavit/argh/archive/refs/tags/$(version).tar.gz', 'https://github.com/adishavit/argh.git';
add_version 'v1.3.2' => '4b76d8c55e97cc0752feee4f00b99dc58464dd030dea9ba257c0a7d24a84f9dd';
on_install sub ($ctx) {
    my $inc = File::Spec->catdir( $ctx->stage_dir, 'include' );
    make_path($inc);
    copy( File::Spec->catfile( $ctx->src_dir, 'argh.h' ), File::Spec->catfile( $inc, 'argh.h' ) ) or die "copy argh.h failed: $!";
};
on_test sub ($ctx) {
    $ctx->check_cxxsnippets(
        <<'CPP',
#include <iostream>
#include <argh.h>
void test(int argc, char* argv[]) {
    argh::parser cmdl;
    cmdl.parse(argc, argv, argh::parser::PREFER_PARAM_FOR_UNREG_OPTION);
    if (cmdl["-v"]) std::cout << "Verbose, I am." << std::endl;
}
CPP
        cxxflags => [ '-std=c++17', '-I' . File::Spec->catdir( $ctx->stage_dir, 'include' ) ]
    );
};
