use v5.40;
use Xeno::Recipe;
#
name 'util-macros';
homepage 'https://www.x.org/';
description 'X.Org: Set of common autoconf macros used by X.Org packages';
license 'MIT';
driver 'autotools';
#
add_urls 'https://xorg.freedesktop.org/archive/individual/util/util-macros-$(version).tar.gz';
add_version '1.20.2' => '4840dd67634f19b22a014a511679093aa899479e0a02a4fc3608d4b3970b5514';
#
add_extsources 'pkgconfig::xorg-macros', 'apt::xutils-dev', when => { plat => 'linux' };
add_extsources 'brew::util-macros', when => { plat => 'macosx' };
