use v5.40;
use File::Spec ();
use Xeno::Recipe;
use Xeno::Util ();
name 'gtk3';
homepage 'https://gtk.org/';
description 'Toolkit for creating graphical user interfaces';
license 'LGPL-2.0-or-later';
driver 'meson';
add_urls 'https://gitlab.gnome.org/GNOME/gtk/-/archive/$(version)/gtk-$(version).tar.gz';
add_version '3.24.51' => 'f3c87a20b3380b69efa720f412a0fea6ab6edce021f8ffaf5c4531fe1321b24f';
add_version '3.24.43' => 'ab197f76719fc875067671247533f8e5bd2bc090568ec17317de410d06397b7f';
add_extsources 'pkgconfig::gtk+-3.0', when => { plat => 'linux' };
add_syslinks qw[rt pthread], when => { plat => 'linux' };
add_tool_deps qw[meson ninja pkg-config];
add_deps qw[glib pango graphene libxkbcommon libxext libiconv at-spi2-core];
add_deps qw[libx11 libxfixes libxcursor libxi libxcomposite libxrandr libxdamage libxinerama];
add_deps 'cairo', opts => { glib => true, xlib => true };
add_deps 'libepoxy', opts => { egl => true, glx => true, x11 => true };
on_load sub ($ctx) {
    $ctx->add_requires( 'gdk-pixbuf', ( $ctx->is_shared ? ( with => ['shared'] ) : () ) );
    $ctx->add_libs(qw[gtk-3 gdk-3 gailutil-3 X11 X11-xcb pangocairo-1.0 pango rt]);
};
on_install sub ($ctx) {
    my $gdk_gl = File::Spec->catfile( $ctx->src_dir, 'gdk', 'x11', 'gdkglcontext-x11.c' );
    if ( -f $gdk_gl ) {
        my $txt = Xeno::Util::read_bytes($gdk_gl);
        $txt =~ s/\Qcairo\/cairo-xlib.h\E/cairo-xlib.h/g;
        Xeno::Util::write_bytes( $gdk_gl, $txt );
    }
    if ( my $smi = $ctx->dep('shared-mime-info') ) {
        if ( defined $smi->prefix ) {
            my $smi_pc = File::Spec->catdir( $smi->prefix, 'share', 'pkgconfig' );
            $ctx->prepend_env_path( 'PKG_CONFIG_PATH', $smi_pc ) if -d $smi_pc;
        }
    }
    $ctx->meson_install( [ '-Dintrospection=false', '-Ddemos=false', '-Dexamples=false', '-Dtests=false' ] );
    for my $sub ( ['include'], [ 'include', 'gtk-3.0' ] ) {
        my $dir = File::Spec->catdir( $ctx->stage_dir, @$sub );
        $ctx->add_include_dirs($dir) if -d $dir;
    }
};
on_test sub ($ctx) {
    $ctx->check_csnippets(<<'C');
#include <gtk/gtk.h>
int main(void) {
    void *fn = (void *)&gtk_application_new;
    return fn ? 0 : 1;
}
C
};
