use v5.40;
use Xeno::Recipe;
name 'msys2';
kind 'toolchain';
homepage 'https://www.msys2.org/';
description 'Software Distribution and Building Platform for Windows';
add_deps 'msys2-base';
add_configs msystem  => { type => 'string', default => 'MSYS',    description => 'Set msys2 system' };
add_configs pathtype => { type => 'string', default => 'inherit', description => 'Set path type' };
on_load sub ($ctx) {
    my $msys = $ctx->option('msystem');
    $ctx->set_receipt_env( MSYSTEM => $msys, MSYS2_PATH_TYPE => $ctx->option('pathtype'), CHERE_INVOKING => '1' );
};
on_install sub ($ctx) {

    # Metapackage wrapping msys2-base environment configurations
};
on_test sub ($ctx) {
    $ctx->run( 'sh', '--version' );
};
