use v5.40;
use Xeno::Recipe;
name 'autotools';
kind 'binary';
license 'GPL-3.0-or-later';
requires qw[autoconf automake libtool];
build sub ($ctx) {

    # Metapackage wrapping autotools suite
};
