use v5.40;
use File::Spec ();
use Xeno::Recipe;
name 'iverilog';
kind 'toolchain';
homepage 'https://steveicarus.github.io/iverilog/';
description 'Icarus Verilog';
add_version '2022.6.11' => sub ($ctx) {
    if ( $ctx->is_windows ) {
        return {
            url              => 'https://github.com/xmake-mirror/iverilog-windows/releases/download/2022.6.11/iverilog-2022.6.11.zip',
            sha256           => '6ce9411bf9468c43df70ae777e6727d47ae4f56413e772455fa93356597b6b7b',
            strip_components => 1
        };
    }
    return {
        git_url => 'https://github.com/steveicarus/iverilog.git',
        ref     => 'v12_0',                                         # or HEAD/default branch
    };
};
add_tool_deps qw[autoconf automake libtool flex bison gperf], when => sub ($ctx) { !$ctx->is_windows };
on_install sub ($ctx) {
    if ( $ctx->is_windows ) {
        Xeno::Util::copy_tree( $ctx->src_dir, $ctx->stage_dir );
    }
    else {
        $ctx->run_in( $ctx->src_dir, 'sh', './autoconf.sh' );
        $ctx->autotools_install;
    }
};
on_test sub ($ctx) {
    my $vl = File::Spec->catfile( $ctx->build_dir, 'hello.vl' );
    Xeno::Util::write_text( $vl, <<'VL' );
module main();
initial
  begin
    $display("Hi there");
    $finish ;
  end
endmodule
VL
    $ctx->run_in( $ctx->build_dir, 'iverilog', 'hello.vl' );
};
