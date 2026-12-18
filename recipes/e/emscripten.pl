use v5.40;
use File::Basename;
use File::Find;
use File::Spec;
use Xeno::Util;
use Xeno::Version;
#
name 'emscripten';
kind 'toolchain';
homepage 'https://emscripten.org/';
description 'Emscripten: An LLVM-to-WebAssembly Compiler.';
license 'MIT';
git_url 'https://github.com/emscripten-core/emsdk.git';
add_urls 'https://github.com/emscripten-core/emsdk/archive/refs/tags/$(version).tar.gz';
add_versions(
    '7.0.5'  => '919b7bfd409fcf53f1f438c94b6247b3331c33c0e92e51f8000d1bbe9441795f',
    '7.0.0'  => 'b2d153874f97b3c41f76b91239407d124c8d22f60a5e1a3f0a4ebc92a44479e4',
    '6.0.0'  => '85c35c690ff6747243cb439076835c2a870df8cc5e8d304fe0800c69f6f6e265',
    '5.0.7'  => '266df4b9644dde18303af05dce7d04854273b0bb527246cb7fb6a09591774ccf',
    '5.0.3'  => '9a44a58bca0a3ea594ea7340d9a726cb58c772144dd37406d1c4e921823a75eb',
    '4.0.23' => 'a91a4c1f42dbb0345faac093161e27d43e9b6964840d8c8d80976ab8d3eaf2d3',
    '4.0.12' => 'd972bf0909718f155aeb5627429230471c94b2a8a3047ee696e2690ec73961cb',
    '3.1.55' => '86a6af30e43d7b501772e5d2993457c924b73f1d1c0a3484a8c6c48452af549f',
    '3.1.42' => 'bbfb6374e2a0e49147edbfe371faa1a3280217aba301ec4674bc41c8c123942a',
    '3.1.25' => 'b8772e32043905b3af4b926f54ac7ca3faf5d5eb93105973c85c56ec60c832d5',
    '3.1.14' => 'd184dd6bc7700d5bacfa8c4b4ff7cd6bca2cbc7b5d1b19732fe8a84935e4a529',
    '1.39.8' => '37b8807cad1aa0a976bbbdee5d3c5efc03e59175efdc555721793824f8c591f4'
);

# Note: xrepo declares add_deps("python"); use add_tool_deps so host python is probed as a binary.
add_tool_deps 'python',  when => { host => 'windows' };
add_tool_deps 'python3', when => { host => [ 'linux', 'macosx', 'bsd' ] };
on_check sub ($ctx) {
    if ( !$ctx->is_plat( 'windows', 'macosx', 'linux' ) || ( $ctx->is_plat('windows') && $ctx->is_arch( 'a64', 'a32' ) ) ) {
        die "toolchain(emscripten): unsupported platform/architecture '" . $ctx->abi->abi_key('binary') . "'\n";
    }
    my $ver = $ctx->version;
    if ( $ctx->is_plat('macosx') && $ctx->is_arch('a64') && $ver && Xeno::Version::compare( $ver, '2.0.21' ) < 0 ) {
        die "toolchain(emscripten): macOS arm64 is only supported for emscripten >= 2.0.21\n";
    }
    if ( $ctx->is_plat('linux') && $ctx->is_arch('a64') && $ver && Xeno::Version::compare( $ver, '3.1.58' ) < 0 ) {
        die "toolchain(emscripten): Linux arm64 is not fully supported for emscripten < 3.1.58.\n";
    }
};
on_load sub ($ctx) {
    $ctx->add_env( 'PATH',  File::Spec->catdir( 'upstream', 'emscripten' ) );
    $ctx->add_env( 'PATH',  '.' );
    $ctx->add_env( 'EMSDK', '.' );
    $ctx->mark_as_pathenv( 'EMSDK', 'EMSDK_NODE' );
    if ( $ctx->is_plat('windows') || $ctx->host_abi->is_windows ) {
        $ctx->mark_as_pathenv( 'EMSDK_PYTHON', 'JAVA_HOME' );
    }
};
on_install sub ($ctx) {
    my $stage = $ctx->stage_dir;
    Xeno::Util::copy_tree( $ctx->src_dir, $stage );
    my $py = $ctx->host_abi->is_windows ? ( $ctx->tool_bin('python') // $ctx->tool_bin('python3') // 'python' ) :
        ( $ctx->tool_bin('python3') // $ctx->tool_bin('python') // 'python3' );
    my $emsdk_py = File::Spec->catfile( $stage, 'emsdk.py' );
    $ctx->run( $py, $emsdk_py, 'install',  $ctx->version );
    $ctx->run( $py, $emsdk_py, 'activate', $ctx->version );
    my $em_dir = File::Spec->catdir( $stage, 'upstream', 'emscripten' );
    $ctx->add_bin_dirs( $em_dir, $stage );
    my $exe = $ctx->host_abi->is_windows ? '.exe' : '';

    # Find bundled node/*/bin
    my $node_root = File::Spec->catdir( $stage, 'node' );
    my $node_bindir;
    if ( -d $node_root ) {
        File::Find::find(
            {   no_chdir => 1,
                wanted   => sub {
                    return                           if defined $node_bindir;
                    $node_bindir = $File::Find::name if -d $File::Find::name && File::Basename::basename($File::Find::name) eq 'bin';
                }
            },
            $node_root
        );
    }
    if ( defined $node_bindir ) {
        my $rel_node = File::Spec->abs2rel( $node_bindir, $stage );
        $ctx->add_env( 'PATH',       $rel_node );
        $ctx->add_env( 'EMSDK_NODE', File::Spec->catfile( $rel_node, "node$exe" ) );
        $ctx->add_bin_dirs($node_bindir);
    }
    my sub first_subdir ($parent) {
        return undef unless -d $parent;
        opendir my $dh, $parent or return undef;
        my @dirs = sort grep { $_ ne '.' && $_ ne '..' && -d File::Spec->catdir( $parent, $_ ) } readdir $dh;
        closedir $dh;
        return @dirs ? File::Spec->catdir( $parent, $dirs[0] ) : undef;
    }
    if ( $ctx->host_abi->is_windows ) {
        if ( my $py_dir = first_subdir( File::Spec->catdir( $stage, 'python' ) ) ) {
            my $rel_py = File::Spec->abs2rel( $py_dir, $stage );
            $ctx->add_env( 'EMSDK_PYTHON', File::Spec->catfile( $rel_py, "python$exe" ) );
        }
        if ( my $java_dir = first_subdir( File::Spec->catdir( $stage, 'java' ) ) ) {
            $ctx->add_env( 'JAVA_HOME', File::Spec->abs2rel( $java_dir, $stage ) );
        }
    }
    my $py_dep = $ctx->dep('python') // $ctx->tool('python3') // $ctx->tool('python');
    if ( Xeno::Version::compare( $ctx->version, '1.39.12' ) < 0 && defined($py_dep) && defined( $py_dep->version ) ) {
        my $pv = eval { Xeno::Version->parse( $py_dep->version ) };
        if ( defined($pv) && ( $pv->core )[0][0] == 3 && -d $em_dir ) {
            if ( opendir my $dh, $em_dir ) {
                for my $f ( readdir $dh ) {
                    my $fp = File::Spec->catfile( $em_dir, $f );
                    next unless -f $fp;
                    my $bytes = Xeno::Util::read_bytes($fp);
                    if ( $bytes =~ s{#!/usr/bin/env python\n}{#!/usr/bin/env python3\n}g ) {
                        Xeno::Util::write_bytes( $fp, $bytes );
                    }
                }
                closedir $dh;
            }
        }
    }
};
on_test sub ($ctx) {
    my $emcc = 'emcc';
    if ( $ctx->host_abi->is_windows ) {
        $emcc .= Xeno::Version::compare( $ctx->version, '6.0.0' ) >= 0 ? '.exe' : '.bat';
    }
    $ctx->run( $emcc, '--version' );
};
