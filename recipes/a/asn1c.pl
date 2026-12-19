use v5.40;
use Xeno::Recipe;
name 'asn1c';
kind 'binary';
homepage 'http://lionet.info/asn1c/';
description 'The ASN.1 Compiler';
driver 'autotools';
add_urls 'https://github.com/vlm/asn1c/archive/refs/tags/$(version).tar.gz';
add_version 'v0.9.29' => 'cdcfa0638d9657da3b114ceef3d6c9919e9e1e4da0de49456f8d9e398826d5ab';
add_tool_deps qw[autoconf automake libtool];
on_install sub ($ctx) {
    $ctx->autotools_install( [ '--mandir=' . File::Spec->catdir( $ctx->stage_dir, 'man' ) ] );
};
on_test sub ($ctx) {
    my $asn = File::Spec->catfile( $ctx->build_dir, 'test.asn1' );
    Xeno::Util::write_text( $asn, <<'ASN' );
MyModule DEFINITIONS ::=
BEGIN
MyTypes ::= SEQUENCE {
   myObjectId    OBJECT IDENTIFIER,
   mySeqOf       SEQUENCE OF MyInt,
   myBitString   BIT STRING {
                        muxToken(0),
                        modemToken(1)
               }
}
MyInt ::= INTEGER (0..65535)
END
ASN
    $ctx->run_in( $ctx->build_dir, 'asn1c', 'test.asn1' );
};
