use v5.40;
use File::Copy qw(copy);
use File::Path qw(make_path);
use File::Spec ();
use Xeno::Recipe;
name 'cmdparser';
kind 'library';
homepage 'https://github.com/FlorianRappl/CmdParser';
description 'A simple and lightweight command line parser using C++11.';
license 'MIT';

# TODO: xmake declares kind library,headeronly.
add_urls 'https://github.com/FlorianRappl/CmdParser.git';
add_version '2024.02.13' => '0c28173f7914c0e47ff12b48f556baa8a5dd0721';
on_install sub ($ctx) {
    my $inc = File::Spec->catdir( $ctx->stage_dir, 'include' );
    make_path($inc);
    copy( File::Spec->catfile( $ctx->src_dir, 'cmdparser.hpp' ), File::Spec->catfile( $inc, 'cmdparser.hpp' ) ) or
        die "copy cmdparser.hpp failed: $!";
};
on_test sub ($ctx) {
    $ctx->check_cxxsnippets(
        <<'CPP',
#include <cmdparser.hpp>
void test(int argc, char** argv) {
    cli::Parser parser(argc, argv);
    (void)parser;
}
CPP
        cxxflags => [ '-std=c++11', '-I' . File::Spec->catdir( $ctx->stage_dir, 'include' ) ]
    );
};
