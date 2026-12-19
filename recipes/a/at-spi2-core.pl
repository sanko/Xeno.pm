use v5.40;
use File::Spec ();
use Xeno::Recipe;
use Xeno::Util ();
name 'at-spi2-core';
homepage 'https://gitlab.gnome.org/GNOME/at-spi2-core';
description 'Contains the DBus interface definitions for AT-SPI - the core of an accessibility stack for free software systems.';
license 'LGPL-2.1';
git_url 'https://gitlab.gnome.org/GNOME/at-spi2-core.git';
driver 'meson';
add_version '2.53.90' => sub ($ctx) {
    ( my $tag_ver = $ctx->version ) =~ s/\./_/g;
    return [
        {   url    => "https://gitlab.gnome.org/GNOME/at-spi2-core/-/archive/AT_SPI2_CORE_$tag_ver/at-spi2-core-AT_SPI2_CORE_$tag_ver.tar.gz",
            sha256 => '6b0a7c15b5fceb69f501e8b6b8bebe9896c35b9edb1ee08fe0b202d488a71363',
            strip_components => 1
        },
        { git_url => 'https://gitlab.gnome.org/GNOME/at-spi2-core.git', ref => "AT_SPI2_CORE_$tag_ver" }
    ];
};
add_tool_deps qw[meson ninja pkg-config];
add_deps qw[glib dbus libx11 libxtst libxi libxml2];
on_load sub ($ctx) {
    $ctx->add_libs(qw[atk-bridge-2.0 atspi atk-1.0]);
};
on_install sub ($ctx) {
    $ctx->meson_install;
    for my $sub ( ['include'], [ 'include', 'at-spi-2.0' ], [ 'include', 'atk-1.0' ], [ 'include', 'at-spi2-atk', '2.0' ] ) {
        my $dir = File::Spec->catdir( $ctx->stage_dir, @$sub );
        $ctx->add_include_dirs($dir) if -d $dir;
    }
    my $pc = File::Spec->catfile( $ctx->stage_dir, 'lib', 'pkgconfig', 'atspi-2.pc' );
    if ( -f $pc ) {
        my $txt = Xeno::Util::read_bytes($pc);
        $txt =~ s/\Q-DG_LOG_DOMAIN="dbind"\E/-DG_LOG_DOMAIN=\\"dbind\\"/g;
        Xeno::Util::write_bytes( $pc, $txt );
    }
};
on_test sub ($ctx) {
    $ctx->check_csnippets(<<'C');
#include <atk-bridge.h>
#include <atk/atk.h>
int main(void) {
    void *f1 = (void *)&atk_bridge_adaptor_init;
    void *f2 = (void *)&atk_object_initialize;
    return (f1 && f2) ? 0 : 1;
}
C
};
