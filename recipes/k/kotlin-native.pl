use v5.40;
use File::Spec ();
use Xeno::Recipe;
name 'kotlin-native';
kind 'toolchain';
homepage 'https://kotlinlang.org';
description 'The Kotlin Programming Language (Native Prebuilt)';
add_version '2.1.21' => sub ($ctx) {
    my $v = '2.1.21';
    if ( $ctx->is_windows && $ctx->is_arch('x64') ) {
        return {
            url              => "https://github.com/JetBrains/kotlin/releases/download/v$v/kotlin-native-prebuilt-windows-x86_64-$v.zip",
            sha256           => '03301473bb9e68dadfdd265857a2a5913a147e700e345d32db73e0a21a2ffbfa',
            strip_components => 1
        };
    }
    elsif ( $ctx->is_plat('macosx') ) {
        my $arch = $ctx->is_arch('a64') ? 'aarch64' : 'x86_64';
        my $suf  = $arch eq 'aarch64'   ? 'aarch64' : 'x86_64';
        return {
            url    => "https://github.com/JetBrains/kotlin/releases/download/v$v/kotlin-native-prebuilt-macos-$suf-$v.tar.gz",
            sha256 => $arch eq 'aarch64' ? '8df16175b962bc4264a5c3b32cb042d91458babbd093c0f36194dc4645f5fe2e' :
                'fc6b5979ec322be803bfac549661aaf0f8f7342aa3bd09008d471fff2757bbdf',
            strip_components => 1
        };
    }
    elsif ( $ctx->is_linux && $ctx->is_arch('x64') ) {
        return {
            url              => "https://github.com/JetBrains/kotlin/releases/download/v$v/kotlin-native-prebuilt-linux-x86_64-$v.tar.gz",
            sha256           => '42fb88529b4039b6ac1961a137ccb1c79fc80315947f3ec31b56834c7ce20d0b',
            strip_components => 1
        };
    }
};
add_deps 'openjdk';
on_load sub ($ctx) {
    $ctx->add_pathenv( 'PATH', 'bin' );
    if ( my $openjdk = $ctx->dep('openjdk') ) {
        if ( defined $openjdk->prefix && -d $openjdk->prefix ) {
            $ctx->set_receipt_env( JAVA_HOME => $openjdk->prefix );
        }
    }
};
on_install sub ($ctx) {
    Xeno::Util::copy_tree( $ctx->src_dir, $ctx->stage_dir );
};
on_test sub ($ctx) {
    my $kt = File::Spec->catfile( $ctx->build_dir, 'hello.kt' );
    Xeno::Util::write_text( $kt, <<'KT' );
fun main() {
    println("Hello, World!")
}
KT
    my $bin = 'kotlinc-native' . ( $ctx->is_windows ? '.bat' : '' );
    my $exe = './hello' .        ( $ctx->is_windows ? '.exe' : '' );
    $ctx->run_in( $ctx->build_dir, $bin, './hello.kt', '-o', 'hello' );
    $ctx->run_in( $ctx->build_dir, $exe );
};
