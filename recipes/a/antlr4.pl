use v5.40;
use File::Spec ();
use Xeno::Recipe;
name 'antlr4';
kind 'binary';
homepage 'https://www.antlr.org';
description 'Powerful parser generator for reading, processing, executing, or translating structured text or binary files.';
license 'BSD-3-Clause';
add_urls 'https://www.antlr.org/download/antlr-$(version)-complete.jar';
add_version '4.13.2' => 'eae2dfa119a64327444672aff63e9ec35a20180dc5b8090b7a6ab85125df4d76';
add_extsources 'pacman::antlr4', 'apt::antlr4', when => { plat => 'linux' };
add_extsources 'brew::antlr', when => { plat => 'macosx' };
add_deps 'openjdk';
on_load sub ($ctx) {
    $ctx->set_receipt_env( CLASSPATH => File::Spec->catdir( 'lib', 'antlr-complete.jar' ) );
};
on_install sub ($ctx) {
    my $lib = File::Spec->catdir( $ctx->stage_dir, 'lib' );
    make_path($lib);
    my @jar = glob( File::Spec->catfile( $ctx->src_dir, '*.jar' ) );
    copy( $jar[0], File::Spec->catfile( $lib, 'antlr-complete.jar' ) ) if @jar;
};
on_test sub ($ctx) {
    $ctx->run( 'java', '-classpath', $ctx->receipt->env_var('CLASSPATH'), 'org.antlr.v4.Tool' );
};
