use v5.40;
use Xeno::Recipe;
name 'esp32-devel';
kind 'toolchain';
homepage 'https://www.espressif.com/en/products/socs';
description 'ESP32 development kit, binds the cross toolchain, prebuilt sdk and flash tool of the selected board';
my %TOOLCHAINS = (
    esp32   => 'xtensa-esp-elf',
    esp32s2 => 'xtensa-esp-elf',
    esp32s3 => 'xtensa-esp-elf',
    esp32c3 => 'riscv32-esp-elf',
    esp32c5 => 'riscv32-esp-elf',
    esp32c6 => 'riscv32-esp-elf',
    esp32h2 => 'riscv32-esp-elf',
    esp32p4 => 'riscv32-esp-elf'
);
add_configs board => { type => 'enum', default => 'esp32', values => [ keys %TOOLCHAINS ], description => 'Target ESP32 board' };
add_configs sdk   => { type => 'bool', default => true, description => 'Bind prebuilt esp-idf sdk libraries' };
add_configs flash => { type => 'bool', default => true, description => 'Bind the flash tool' };
on_load sub ($ctx) {
    my $board = $ctx->option('board');
    my $tc    = $TOOLCHAINS{$board} // die "Unsupported board '$board'\n";
    $ctx->add_requires($tc);
    $ctx->add_requires('esptool')            if $ctx->option('flash');
    $ctx->add_requires('esp32-arduino-libs') if $ctx->option('sdk');     # (assumes recipe exists or falls back to xrepo)
    $ctx->set_receipt_env( ESP32_BOARD => $board, ESP32_GCC_PREFIX => "$tc-" );
};
on_install sub ($ctx) {

    # Toolchains and SDKs are brought in via resolved dependencies; toolchain package itself is a metapackage.
};
on_test sub ($ctx) {
    my $board = $ctx->option('board');
    my $gcc   = $TOOLCHAINS{$board} . '-gcc' . ( $ctx->is_windows ? '.exe' : '' );
    $ctx->run( $gcc,      '--version' );
    $ctx->run( 'esptool', 'version' ) if $ctx->option('flash');
};
