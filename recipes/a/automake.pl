use v5.40;
use Xeno::Recipe;
name 'automake';
kind 'binary';
homepage 'https://www.gnu.org/software/automake/';
description 'A tool for automatically generating Makefile.in files compliant with the GNU Coding Standards.';
license 'GPL-2.0-or-later';
driver 'autotools';
urls 'https://ftpmirror.gnu.org/gnu/automake/automake-$(version).tar.gz';
version '1.16.5' => '07bd24ad08a64bc17250ce09ec56e921d6343903943e99ccf63bbf0705e34605';
extsources 'apt::automake', 'pacman::automake', when => { plat => 'linux' };
requires 'autoconf';
build sub ($ctx) {
    $ctx->autotools_install;
    my $aclocal = File::Spec->catdir( $ctx->stage_dir, 'share', 'aclocal' );
    make_path($aclocal);
    Xeno::Util::write_text( File::Spec->catfile( $aclocal, 'dirlist' ), "/usr/local/share/aclocal\n/usr/share/aclocal\n" );
};
