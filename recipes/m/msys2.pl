use v5.40;
use Xeno::Recipe;
name 'msys2';
kind 'toolchain';
homepage 'https://www.msys2.org/';
description 'Software Distribution and Building Platform for Windows';
requires 'msys2-base';
option msystem  => { type => 'string', default => 'MSYS',    description => 'Set msys2 system' };
option pathtype => { type => 'string', default => 'inherit', description => 'Set path type' };
on_load sub ($ctx) {
    my $msys = $ctx->option('msystem');
    $ctx->set_receipt_env( MSYSTEM => $msys, MSYS2_PATH_TYPE => $ctx->option('pathtype'), CHERE_INVOKING => '1' );
};
build sub ($ctx) {

    # Metapackage wrapping msys2-base environment configurations
};
test sub ($ctx) {
    $ctx->run( 'sh', '--version' );
};
