use v5.40;
use Xeno::Recipe;
name 'autotools';
kind 'binary';
license 'GPL-3.0-or-later';
add_deps qw[autoconf automake libtool];
on_install sub ($ctx) {

    # Metapackage wrapping autotools suite
};
