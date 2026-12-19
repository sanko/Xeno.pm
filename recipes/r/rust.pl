use v5.40;
use Xeno::Recipe;
name 'rust';
kind 'toolchain';
homepage 'https://rust-lang.org';
description 'Rust is a general-purpose programming language emphasizing performance, type safety, and concurrency.';
add_version '1.86.0' => {};
add_deps 'ca-certificates';
add_deps 'rustup';
on_install sub ($ctx) {
    my $rustup = $ENV{RUSTUP_HOME} // die "RUSTUP_HOME not found\n";
    $ctx->run( 'rustup', 'install', '--no-self-update', '1.86.0' );
    my $toolchain_dir = File::Spec->catdir( $rustup, 'toolchains', '1.86.0-*' );
    my @dirs          = glob($toolchain_dir);
    die "Rustup toolchain not found\n" unless @dirs;
    Xeno::Util::copy_tree( $dirs[0], $ctx->stage_dir );
    $ctx->set_receipt_env( RC => File::Spec->catfile( 'bin', 'rustc' . ( $ctx->is_windows ? '.exe' : '' ) ) );
};
on_test sub ($ctx) {
    $ctx->run( 'cargo', '--version' );
    $ctx->run( 'rustc', '--version' );
};
