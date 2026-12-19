use v5.40;
use File::Copy qw(copy);
use File::Path qw(make_path);
use File::Spec ();
use Xeno::Recipe;
name 'cmdline';
kind 'library';
homepage 'https://github.com/tanakh/cmdline';
description 'A Command Line Parser';
license 'BSD-3-Clause';

# TODO: xmake declares kind library,headeronly and on_install constrained to linux/macosx/bsd/mingw.
add_urls 'https://github.com/tanakh/cmdline.git';
add_version '2014.2.4' => 'e4cd007fb8f0314002d9a5b4d82939106e4144e4';
on_install sub ($ctx) {
    my $inc = File::Spec->catdir( $ctx->stage_dir, 'include' );
    make_path($inc);
    copy( File::Spec->catfile( $ctx->src_dir, 'cmdline.h' ), File::Spec->catfile( $inc, 'cmdline.h' ) ) or die "copy cmdline.h failed: $!";
};
on_test sub ($ctx) {
    $ctx->check_cxxsnippets(
        <<'CPP',
#include <cmdline.h>
void test() {
    cmdline::parser a;
    a.add<std::string>("host", 'h', "host name", true, "");
    a.add<int>("port", 'p', "port number", false, 80, cmdline::range(1, 65535));
    a.add("gzip", '\0', "gzip when transfer");
}
CPP
        cxxflags => [ '-I' . File::Spec->catdir( $ctx->stage_dir, 'include' ) ]
    );
};
