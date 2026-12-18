use v5.40;
use File::Spec ();
use Xeno::Recipe;
name 'libx11';
homepage 'https://www.x.org/';
description 'X.Org: Core X11 protocol client library';
license 'X11';
add_urls 'https://www.x.org/archive/individual/lib/libX11-$(version).tar.gz';
add_version '1.8.13' => 'acf0e7cd7541110e6330ecb539441a2d53061f386ec7be6906dfde0de2598470';
add_version '1.8.12' => '220fbcf54b6e4d8dc40076ff4ab87954358019982490b33c7802190b62d89ce1';
add_version '1.8.7'  => '793ebebf569f12c864b77401798d38814b51790fce206e01a431e5feb982e20b';
add_version '1.8.1'  => 'd52f0a7c02a45449f37b0831d99ff936d92eb4ce8b4c97dc17a63cea79ce5a76';
add_version '1.7.3'  => '029acf61e7e760a3150716b145a58ce5052ee953e8cccc8441d4f550c420debb';
add_version '1.7.0'  => 'c48ec61785ec68fc6a9a6aca0a9578393414fe2562e3cc9cca30234345c7b6ac';
add_version '1.6.9'  => 'b8c0930a9b25de15f3d773288cacd5e2f0a4158e194935615c52aeceafd1107b';
add_extsources 'apt::libx11-dev', 'pacman::libx11', when => { plat => 'linux' };
add_extsources 'brew::libx11',    when => { plat => 'macosx' };
add_extsources 'pkgconfig::x11',  'apt::libx11-dev', 'pacman::libx11', when => { plat => 'linux' };
add_syslinks 'dl', when => { plat => [qw(linux bsd)] };
add_configs shared => { type => 'bool', default => true, description => 'Build shared library' };
on_load sub ($ctx) {
    $ctx->add_requires( 'libxcb', opts => { shared => $ctx->is_shared } );
    if ( $ctx->is_plat(qw[macosx linux bsd]) ) {
        $ctx->add_requires_tool('pkg-config');
        $ctx->add_requires(qw[util-macros xtrans xorgproto]);
    }
    $ctx->add_requires_tool('gnu-sed') if $ctx->is_plat('macosx');
};
on_install sub ($ctx) {
    my @configs = (
        '--sysconfdir=' . File::Spec->catdir( $ctx->stage_dir, 'etc' ), '--localstatedir=' . File::Spec->catdir( $ctx->stage_dir, 'var' ),
        '--disable-dependency-tracking',                                '--disable-silent-rules',
        '--enable-unix-transport',                                      '--enable-tcp-transport',
        '--enable-ipv6',                                                '--enable-loadable-i18n',
        '--enable-xthreads',                                            '--enable-specs=no'
    );
    push @configs, '--with-pic'                   if $ctx->option('pic');
    push @configs, '--disable-malloc0returnsnull' if $ctx->is_cross;
    $ctx->autotools_install( \@configs );
};
on_test sub ($ctx) {
    $ctx->check_csnippets(<<'C');
#include <X11/Xlib.h>
int main(void) {
    void *fn = (void *)&XOpenDisplay;
    return fn ? 0 : 1;
}
C
};
