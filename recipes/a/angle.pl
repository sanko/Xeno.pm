use v5.40;
use File::Copy  qw[copy];
use File::Path  qw[make_path];
use File::Spec  ();
use Xeno::Fetch ();
use Xeno::Recipe;
use Xeno::Util ();
name 'angle';
homepage 'https://chromium.googlesource.com/angle/angle';
description 'ANGLE - Almost Native Graphics Layer Engine';
license 'BSD-3-Clause';
driver 'cmake';
add_urls 'https://github.com/google/angle/archive/refs/heads/chromium/$(version).zip';
add_version '6288' => '0d3bcf5bfd9eecd2b1635a6220a18f52a27ae5823928d4b6b083c54c163f963b';

# Options mirroring gni/angle.gni & xmake.lua
add_configs enable_cl         => { type => 'bool', default => false };
add_configs with_capture      => { type => 'bool', default => false };
add_configs use_x11           => { type => 'bool', default => sub ($ctx) { $ctx->is_linux } };
add_configs use_wayland       => { type => 'bool', default => false };
add_configs use_libpci        => { type => 'bool', default => false };
add_configs enable_null       => { type => 'bool', default => false };
add_configs enable_d3d9       => { type => 'bool', default => sub ($ctx) { $ctx->is_windows } };
add_configs enable_d3d11      => { type => 'bool', default => sub ($ctx) { $ctx->is_windows } };
add_configs enable_gl         => { type => 'bool', default => true };
add_configs enable_metal      => { type => 'bool', default => sub ($ctx) { $ctx->is_plat('macosx') } };
add_configs enable_vulkan     => { type => 'bool', default => false };
add_configs enable_gl_desktop => { type => 'bool', default => sub ($ctx) { $ctx->is_plat(qw[windows macosx linux]) } };
add_configs enable_hlsl       => { type => 'bool', default => sub ($ctx) { $ctx->is_windows } };
add_configs enable_essl       => { type => 'bool', default => true };
add_configs enable_glsl       => { type => 'bool', default => true };
add_configs enable_wgpu       => { type => 'bool', default => false };
add_configs enable_cgl        => { type => 'bool', default => sub ($ctx) { $ctx->is_plat('macosx') } };
add_configs enable_eagl       => { type => 'bool', default => sub ($ctx) { $ctx->is_plat('iphoneos') } };
add_tool_deps 'cmake';
add_tool_deps 'python@3.x';
add_deps 'zlib';
add_deps qw[libx11 libxext libxi], when => '+use_x11';
add_deps 'wayland',                when => '+use_wayland';
add_deps 'pciutils',               when => '+use_libpci';
add_deps 'vulkansdk',              when => '+enable_vulkan';
add_recommends 'opengl', when => '+enable_gl_desktop';
add_syslinks qw[user32 gdi32 dxgi dxguid d3d9 delayimp opengl32], when => { plat => 'windows' };
add_syslinks 'objc',                                              when => { plat => 'macosx' };
add_frameworks qw[CoreFoundation CoreGraphics IOKit Metal IOSurface QuartzCore Cocoa OpenGL], when => { plat => 'macosx' };
add_syslinks 'dl', when => { plat => 'linux' };
on_load sub ($ctx) {
    if ( $ctx->is_windows ) {
        $ctx->add_libs(qw[libEGL libGLESv2 libANGLE]);
        $ctx->add_ldflags('/DELAYLOAD:d3d9.dll') if $ctx->is_msvc && $ctx->option('enable_d3d9');
        $ctx->add_defines( 'WIN32_LEAN_AND_MEAN', 'NOMINMAX' );
    }
    else {
        $ctx->add_libs(qw[EGL GLESv2 ANGLE]);
    }
    if ( $ctx->is_static ) {
        $ctx->add_defines( 'ANGLE_EXPORT=', 'ANGLE_STATIC=1', 'ANGLE_UTIL_EXPORT=', 'EGLAPI=', 'GL_APICALL=', 'GL_API=', 'KHRONOS_STATIC' );
    }
};
on_install sub ($ctx) {
    my $src = $ctx->src_dir;
    my $bld = $ctx->build_dir;

    # 1. Fetch chromium_zlib wrapper dependency
    my $fetcher  = Xeno::Fetch->new;
    my $zlib_res = File::Spec->catdir( $bld, 'res', 'chromium_zlib' );
    $fetcher->checkout_git( 'https://github.com/xmake-mirror/chromium_zlib.git', $zlib_res, ref => '646b7f569718921d7d4b5b8e22572ff6c76f2596' );
    Xeno::Util::copy_tree( File::Spec->catdir( $zlib_res, 'google' ), File::Spec->catdir( $src, 'third_party', 'zlib', 'google' ) );

    # 2. Generate angle_commit.h and ANGLEShaderProgramVersion.h via Python
    my $py = $ctx->tool_bin( 'python', 'python3' ) // $ctx->tool_bin('python') // $ctx->find_tool('python3') // $ctx->find_tool('python') // 'python';
    my $gen_root = File::Spec->catdir( $bld,      'gen' );
    my $gen_dir  = File::Spec->catdir( $gen_root, 'angle' );
    make_path($gen_dir);
    my $resp_file = File::Spec->catfile( $gen_root, 'response' );
    Xeno::Util::write_bytes( $resp_file, '' );
    $ctx->run_src( $py, './src/commit_id.py', 'gen', File::Spec->catfile( $gen_dir, 'angle_commit.h' ) );
    $ctx->run_src( $py, './src/program_serialize_data_version.py', File::Spec->catfile( $gen_dir, 'ANGLEShaderProgramVersion.h' ), $resp_file );

    # 3. Assemble source lists for ANGLE, GLESv2, and EGL
    my @angle_srcs = qw[
        third_party/zlib/google/compression_utils_portable.cc
        src/common/Float16ToFloat32.cpp
        src/common/MemoryBuffer.cpp
        src/common/PackedEGLEnums_autogen.cpp
        src/common/PackedEnums.cpp
        src/common/PackedGLEnums_autogen.cpp
        src/common/PoolAlloc.cpp
        src/common/RingBufferAllocator.cpp
        src/common/WorkerThread.cpp
        src/common/aligned_memory.cpp
        src/common/android_util.cpp
        src/common/angleutils.cpp
        src/common/base/anglebase/sha1.cc
        src/common/debug.cpp
        src/common/entry_points_enum_autogen.cpp
        src/common/event_tracer.cpp
        src/common/mathutil.cpp
        src/common/matrix_utils.cpp
        src/common/platform_helpers.cpp
        src/common/string_utils.cpp
        src/common/system_utils.cpp
        src/common/tls.cpp
        src/common/uniform_type_info_autogen.cpp
        src/common/utilities.cpp
        src/common/CompiledShaderState.cpp
        src/common/angle_version_info.cpp
        src/common/third_party/xxhash/xxhash.c
        src/image_util/copyimage.cpp
        src/image_util/imageformats.cpp
        src/image_util/loadimage.cpp
        src/image_util/loadimage_astc.cpp
        src/image_util/loadimage_etc.cpp
        src/image_util/loadimage_paletted.cpp
        src/image_util/storeimage_paletted.cpp
        src/image_util/AstcDecompressorNoOp.cpp
        src/gpu_info_util/SystemInfo.cpp
        src/libANGLE/entry_points_utils.cpp
        src/compiler/preprocessor/DiagnosticsBase.cpp
        src/compiler/preprocessor/DirectiveHandlerBase.cpp
        src/compiler/preprocessor/DirectiveParser.cpp
        src/compiler/preprocessor/Input.cpp
        src/compiler/preprocessor/Lexer.cpp
        src/compiler/preprocessor/Macro.cpp
        src/compiler/preprocessor/MacroExpander.cpp
        src/compiler/preprocessor/Preprocessor.cpp
        src/compiler/preprocessor/Token.cpp
        src/compiler/preprocessor/preprocessor_lex_autogen.cpp
        src/compiler/preprocessor/preprocessor_tab_autogen.cpp
        src/compiler/translator/BaseTypes.cpp
        src/compiler/translator/BuiltInFunctionEmulator.cpp
        src/compiler/translator/CallDAG.cpp
        src/compiler/translator/CodeGen.cpp
        src/compiler/translator/CollectVariables.cpp
        src/compiler/translator/Compiler.cpp
        src/compiler/translator/ConstantUnion.cpp
        src/compiler/translator/Declarator.cpp
        src/compiler/translator/Diagnostics.cpp
        src/compiler/translator/DirectiveHandler.cpp
        src/compiler/translator/ExtensionBehavior.cpp
        src/compiler/translator/FlagStd140Structs.cpp
        src/compiler/translator/FunctionLookup.cpp
        src/compiler/translator/HashNames.cpp
        src/compiler/translator/ImmutableStringBuilder.cpp
        src/compiler/translator/InfoSink.cpp
        src/compiler/translator/Initialize.cpp
        src/compiler/translator/InitializeDll.cpp
        src/compiler/translator/IntermNode.cpp
        src/compiler/translator/IsASTDepthBelowLimit.cpp
        src/compiler/translator/Operator.cpp
        src/compiler/translator/OutputTree.cpp
        src/compiler/translator/ParseContext.cpp
        src/compiler/translator/PoolAlloc.cpp
        src/compiler/translator/QualifierTypes.cpp
        src/compiler/translator/ShaderLang.cpp
        src/compiler/translator/ShaderVars.cpp
        src/compiler/translator/Symbol.cpp
        src/compiler/translator/SymbolTable.cpp
        src/compiler/translator/SymbolUniqueId.cpp
        src/compiler/translator/Types.cpp
        src/compiler/translator/ValidateAST.cpp
        src/compiler/translator/ValidateBarrierFunctionCall.cpp
        src/compiler/translator/ValidateClipCullDistance.cpp
        src/compiler/translator/ValidateGlobalInitializer.cpp
        src/compiler/translator/ValidateLimitations.cpp
        src/compiler/translator/ValidateMaxParameters.cpp
        src/compiler/translator/ValidateOutputs.cpp
        src/compiler/translator/ValidateSwitch.cpp
        src/compiler/translator/ValidateTypeSizeLimitations.cpp
        src/compiler/translator/ValidateVaryingLocations.cpp
        src/compiler/translator/VariablePacker.cpp
        src/compiler/translator/blocklayout.cpp
        src/compiler/translator/glslang_lex_autogen.cpp
        src/compiler/translator/glslang_tab_autogen.cpp
        src/compiler/translator/tree_ops/ClampFragDepth.cpp
        src/compiler/translator/tree_ops/ClampIndirectIndices.cpp
        src/compiler/translator/tree_ops/ClampPointSize.cpp
        src/compiler/translator/tree_ops/DeclareAndInitBuiltinsForInstancedMultiview.cpp
        src/compiler/translator/tree_ops/DeclarePerVertexBlocks.cpp
        src/compiler/translator/tree_ops/DeferGlobalInitializers.cpp
        src/compiler/translator/tree_ops/EmulateGLFragColorBroadcast.cpp
        src/compiler/translator/tree_ops/EmulateMultiDrawShaderBuiltins.cpp
        src/compiler/translator/tree_ops/FoldExpressions.cpp
        src/compiler/translator/tree_ops/ForcePrecisionQualifier.cpp
        src/compiler/translator/tree_ops/InitializeVariables.cpp
        src/compiler/translator/tree_ops/MonomorphizeUnsupportedFunctions.cpp
        src/compiler/translator/tree_ops/PreTransformTextureCubeGradDerivatives.cpp
        src/compiler/translator/tree_ops/PruneEmptyCases.cpp
        src/compiler/translator/tree_ops/PruneNoOps.cpp
        src/compiler/translator/tree_ops/RecordConstantPrecision.cpp
        src/compiler/translator/tree_ops/RemoveArrayLengthMethod.cpp
        src/compiler/translator/tree_ops/RemoveAtomicCounterBuiltins.cpp
        src/compiler/translator/tree_ops/RemoveDynamicIndexing.cpp
        src/compiler/translator/tree_ops/RemoveInactiveInterfaceVariables.cpp
        src/compiler/translator/tree_ops/RemoveInvariantDeclaration.cpp
        src/compiler/translator/tree_ops/RemoveUnreferencedVariables.cpp
        src/compiler/translator/tree_ops/RescopeGlobalVariables.cpp
        src/compiler/translator/tree_ops/RewriteArrayOfArrayOfOpaqueUniforms.cpp
        src/compiler/translator/tree_ops/RewriteAtomicCounters.cpp
        src/compiler/translator/tree_ops/RewriteCubeMapSamplersAs2DArray.cpp
        src/compiler/translator/tree_ops/RewriteDfdy.cpp
        src/compiler/translator/tree_ops/RewritePixelLocalStorage.cpp
        src/compiler/translator/tree_ops/RewriteStructSamplers.cpp
        src/compiler/translator/tree_ops/RewriteTexelFetchOffset.cpp
        src/compiler/translator/tree_ops/SeparateDeclarations.cpp
        src/compiler/translator/tree_ops/SeparateStructFromUniformDeclarations.cpp
        src/compiler/translator/tree_ops/SimplifyLoopConditions.cpp
        src/compiler/translator/tree_ops/SplitSequenceOperator.cpp
        src/compiler/translator/tree_util/DriverUniform.cpp
        src/compiler/translator/tree_util/FindFunction.cpp
        src/compiler/translator/tree_util/FindMain.cpp
        src/compiler/translator/tree_util/FindPreciseNodes.cpp
        src/compiler/translator/tree_util/FindSymbolNode.cpp
        src/compiler/translator/tree_util/IntermNodePatternMatcher.cpp
        src/compiler/translator/tree_util/IntermNode_util.cpp
        src/compiler/translator/tree_util/IntermTraverse.cpp
        src/compiler/translator/tree_util/ReplaceArrayOfMatrixVarying.cpp
        src/compiler/translator/tree_util/ReplaceClipCullDistanceVariable.cpp
        src/compiler/translator/tree_util/ReplaceShadowingVariables.cpp
        src/compiler/translator/tree_util/ReplaceVariable.cpp
        src/compiler/translator/tree_util/RewriteSampleMaskVariable.cpp
        src/compiler/translator/tree_util/RunAtTheBeginningOfShader.cpp
        src/compiler/translator/tree_util/RunAtTheEndOfShader.cpp
        src/compiler/translator/tree_util/SpecializationConstant.cpp
        src/compiler/translator/util.cpp
        src/libANGLE/AttributeMap.cpp
        src/libANGLE/BlobCache.cpp
        src/libANGLE/Buffer.cpp
        src/libANGLE/Caps.cpp
        src/libANGLE/Compiler.cpp
        src/libANGLE/Config.cpp
        src/libANGLE/Context.cpp
        src/libANGLE/ContextMutex.cpp
        src/libANGLE/Context_gles_1_0.cpp
        src/libANGLE/Debug.cpp
        src/libANGLE/Device.cpp
        src/libANGLE/Display.cpp
        src/libANGLE/EGLSync.cpp
        src/libANGLE/Error.cpp
        src/libANGLE/Fence.cpp
        src/libANGLE/Framebuffer.cpp
        src/libANGLE/FramebufferAttachment.cpp
        src/libANGLE/GLES1Renderer.cpp
        src/libANGLE/GLES1State.cpp
        src/libANGLE/GlobalMutex.cpp
        src/libANGLE/HandleAllocator.cpp
        src/libANGLE/Image.cpp
        src/libANGLE/ImageIndex.cpp
        src/libANGLE/IndexRangeCache.cpp
        src/libANGLE/LoggingAnnotator.cpp
        src/libANGLE/MemoryObject.cpp
        src/libANGLE/MemoryProgramCache.cpp
        src/libANGLE/MemoryShaderCache.cpp
        src/libANGLE/Observer.cpp
        src/libANGLE/Overlay.cpp
        src/libANGLE/OverlayWidgets.cpp
        src/libANGLE/Overlay_autogen.cpp
        src/libANGLE/Overlay_font_autogen.cpp
        src/libANGLE/PixelLocalStorage.cpp
        src/libANGLE/Platform.cpp
        src/libANGLE/Program.cpp
        src/libANGLE/ProgramExecutable.cpp
        src/libANGLE/ProgramLinkedResources.cpp
        src/libANGLE/ProgramPipeline.cpp
        src/libANGLE/Query.cpp
        src/libANGLE/Renderbuffer.cpp
        src/libANGLE/ResourceManager.cpp
        src/libANGLE/Sampler.cpp
        src/libANGLE/Semaphore.cpp
        src/libANGLE/Shader.cpp
        src/libANGLE/ShareGroup.cpp
        src/libANGLE/State.cpp
        src/libANGLE/Stream.cpp
        src/libANGLE/Surface.cpp
        src/libANGLE/Texture.cpp
        src/libANGLE/Thread.cpp
        src/libANGLE/TransformFeedback.cpp
        src/libANGLE/Uniform.cpp
        src/libANGLE/VaryingPacking.cpp
        src/libANGLE/VertexArray.cpp
        src/libANGLE/VertexAttribute.cpp
        src/libANGLE/angletypes.cpp
        src/libANGLE/context_private_call_gles.cpp
        src/libANGLE/es3_copy_conversion_table_autogen.cpp
        src/libANGLE/format_map_autogen.cpp
        src/libANGLE/format_map_desktop.cpp
        src/libANGLE/formatutils.cpp
        src/libANGLE/gles_extensions_autogen.cpp
        src/libANGLE/queryconversions.cpp
        src/libANGLE/queryutils.cpp
        src/libANGLE/renderer/BufferImpl.cpp
        src/libANGLE/renderer/ContextImpl.cpp
        src/libANGLE/renderer/DeviceImpl.cpp
        src/libANGLE/renderer/DisplayImpl.cpp
        src/libANGLE/renderer/EGLReusableSync.cpp
        src/libANGLE/renderer/EGLSyncImpl.cpp
        src/libANGLE/renderer/Format_table_autogen.cpp
        src/libANGLE/renderer/FramebufferImpl.cpp
        src/libANGLE/renderer/ImageImpl.cpp
        src/libANGLE/renderer/ProgramImpl.cpp
        src/libANGLE/renderer/ProgramPipelineImpl.cpp
        src/libANGLE/renderer/QueryImpl.cpp
        src/libANGLE/renderer/RenderbufferImpl.cpp
        src/libANGLE/renderer/ShaderImpl.cpp
        src/libANGLE/renderer/SurfaceImpl.cpp
        src/libANGLE/renderer/TextureImpl.cpp
        src/libANGLE/renderer/TransformFeedbackImpl.cpp
        src/libANGLE/renderer/VertexArrayImpl.cpp
        src/libANGLE/renderer/driver_utils.cpp
        src/libANGLE/renderer/load_functions_table_autogen.cpp
        src/libANGLE/renderer/renderer_utils.cpp
        src/libANGLE/validationEGL.cpp
        src/libANGLE/validationES.cpp
        src/libANGLE/validationES1.cpp
        src/libANGLE/validationES2.cpp
        src/libANGLE/validationES3.cpp
        src/libANGLE/validationES31.cpp
        src/libANGLE/validationES32.cpp
        src/libANGLE/validationESEXT.cpp
        src/libANGLE/capture/FrameCapture_mock.cpp
        src/libANGLE/capture/serialize_mock.cpp
    ];
    my @glesv2_srcs = qw[
        src/libGLESv2/egl_ext_stubs.cpp
        src/libGLESv2/egl_stubs.cpp
        src/libGLESv2/entry_points_egl_autogen.cpp
        src/libGLESv2/entry_points_egl_ext_autogen.cpp
        src/libGLESv2/entry_points_gles_1_0_autogen.cpp
        src/libGLESv2/entry_points_gles_2_0_autogen.cpp
        src/libGLESv2/entry_points_gles_3_0_autogen.cpp
        src/libGLESv2/entry_points_gles_3_1_autogen.cpp
        src/libGLESv2/entry_points_gles_3_2_autogen.cpp
        src/libGLESv2/entry_points_gles_ext_autogen.cpp
        src/libGLESv2/global_state.cpp
        src/libGLESv2/libGLESv2_autogen.cpp
        src/libGLESv2/proc_table_egl_autogen.cpp
    ];
    my @egl_srcs = qw[
        src/libEGL/libEGL_autogen.cpp
    ];
    my @angle_defs = (
        'LIBANGLE_IMPLEMENTATION',           'GL_GLES_PROTOTYPES=0', 'EGL_EGL_PROTOTYPES=0', 'ANGLE_OUTSIDE_WEBKIT',
        'ANGLE_ENABLE_SHARE_CONTEXT_LOCK=1', 'ANGLE_ENABLE_CONTEXT_MUTEX=1'
    );
    my @global_defs = ();
    my @angle_links = ();
    my @angle_ld    = ();

    if ( $ctx->is_static ) {
        push @global_defs, 'ANGLE_EXPORT=', 'ANGLE_STATIC=1', 'ANGLE_UTIL_EXPORT=', 'EGLAPI=', 'GL_APICALL=', 'GL_API=';
    }
    push @angle_srcs, $ctx->is_android ? 'src/common/backtrace_utils_android.cpp' : 'src/common/backtrace_utils_noop.cpp';
    if ( $ctx->is_linux || $ctx->is_android ) {
        push @angle_srcs, qw[src/common/system_utils_linux.cpp src/common/system_utils_posix.cpp];
    }
    if ( $ctx->is_apple ) {
        push @angle_srcs, qw[
            src/common/apple_platform_utils.mm
            src/common/system_utils_apple.cpp
            src/common/system_utils_posix.cpp
        ];
        if ( $ctx->is_plat('macosx') ) {
            push @angle_srcs, qw[
                src/common/gl/cgl/FunctionsCGL.cpp
                src/common/system_utils_mac.cpp
                src/gpu_info_util/SystemInfo_apple.mm
                src/gpu_info_util/SystemInfo_macos.mm
                src/libANGLE/renderer/driver_utils_mac.mm
            ];
            push @angle_links, '-framework CoreFoundation', '-framework CoreGraphics', '-framework IOKit';
        }
        elsif ( $ctx->is_plat('iphoneos') ) {
            push @angle_srcs, qw[
                src/common/system_utils_ios.cpp
                src/gpu_info_util/SystemInfo_apple.mm
                src/gpu_info_util/SystemInfo_ios.cpp
                src/libANGLE/renderer/driver_utils_ios.mm
            ];
        }
    }
    if ( $ctx->is_windows ) {
        push @angle_srcs, qw[
            src/common/system_utils_win.cpp
            src/common/system_utils_win32.cpp
            src/gpu_info_util/SystemInfo_win.cpp
        ];
        push @angle_defs,  'ANGLE_IS_WIN', 'ANGLE_PLATFORM_EXPORT=', 'WIN32_LEAN_AND_MEAN', 'NOMINMAX';
        push @angle_links, 'setupapi',     'dxgi',                   'user32',              'gdi32';
    }
    elsif ( $ctx->is_android ) {
        push @angle_srcs,  'src/gpu_info_util/SystemInfo_android.cpp';
        push @angle_defs,  'ANGLE_USE_ANDROID_TLS_SLOT=1', 'ANGLE_ENABLE_GLOBAL_MUTEX_LOAD_TIME_ALLOCATE=1';
        push @angle_links, 'android';
    }
    else {
        push @angle_defs, 'ANGLE_PLATFORM_EXPORT=';
        if ( $ctx->is_linux ) {
            push @angle_srcs,  'src/gpu_info_util/SystemInfo_linux.cpp';
            push @angle_defs,  'ANGLE_IS_LINUX';
            push @angle_links, 'dl';
        }
    }
    if ( $ctx->option('use_x11') ) {
        push @angle_srcs, qw[
            src/gpu_info_util/SystemInfo_x11.cpp
            src/third_party/libXNVCtrl/NVCtrl.c
        ];
        push @angle_defs, 'GPU_INFO_USE_X11', 'ANGLE_USE_X11';
    }
    if ( $ctx->option('use_wayland') ) {
        push @angle_defs, 'ANGLE_USE_WAYLAND';
    }
    if ( $ctx->option('use_libpci') ) {
        push @angle_srcs, 'src/gpu_info_util/SystemInfo_libpci.cpp';
        push @angle_defs, 'GPU_INFO_USE_LIBPCI';
    }

    # Backends
    if ( $ctx->option('enable_null') ) {
        push @angle_defs, 'ANGLE_ENABLE_NULL';
        push @angle_srcs, qw[
            src/libANGLE/renderer/null/BufferNULL.cpp
            src/libANGLE/renderer/null/CompilerNULL.cpp
            src/libANGLE/renderer/null/ContextNULL.cpp
            src/libANGLE/renderer/null/DeviceNULL.cpp
            src/libANGLE/renderer/null/DisplayNULL.cpp
            src/libANGLE/renderer/null/FenceNVNULL.cpp
            src/libANGLE/renderer/null/FramebufferNULL.cpp
            src/libANGLE/renderer/null/ImageNULL.cpp
            src/libANGLE/renderer/null/ProgramExecutableNULL.cpp
            src/libANGLE/renderer/null/ProgramNULL.cpp
            src/libANGLE/renderer/null/ProgramPipelineNULL.cpp
            src/libANGLE/renderer/null/QueryNULL.cpp
            src/libANGLE/renderer/null/RenderbufferNULL.cpp
            src/libANGLE/renderer/null/SamplerNULL.cpp
            src/libANGLE/renderer/null/ShaderNULL.cpp
            src/libANGLE/renderer/null/SurfaceNULL.cpp
            src/libANGLE/renderer/null/SyncNULL.cpp
            src/libANGLE/renderer/null/TextureNULL.cpp
            src/libANGLE/renderer/null/TransformFeedbackNULL.cpp
            src/libANGLE/renderer/null/VertexArrayNULL.cpp
        ];
    }
    if ( $ctx->option('enable_cl') ) {
        push @angle_defs, 'ANGLE_ENABLE_CL_PASSTHROUGH';
        push @angle_srcs, 'src/common/PackedCLEnums_autogen.cpp';
    }
    if ( $ctx->option('enable_glsl') ) {
        push @angle_defs, 'ANGLE_ENABLE_GLSL';
        push @angle_srcs, qw[
            src/compiler/translator/glsl/OutputGLSLBase.cpp
            src/compiler/translator/glsl/OutputGLSL.cpp
            src/compiler/translator/glsl/BuiltInFunctionEmulatorGLSL.cpp
            src/compiler/translator/glsl/ExtensionGLSL.cpp
            src/compiler/translator/glsl/TranslatorGLSL.cpp
            src/compiler/translator/glsl/VersionGLSL.cpp
            src/compiler/translator/tree_ops/glsl/RegenerateStructNames.cpp
            src/compiler/translator/tree_ops/glsl/RewriteRepeatedAssignToSwizzled.cpp
            src/compiler/translator/tree_ops/glsl/ScalarizeVecAndMatConstructorArgs.cpp
            src/compiler/translator/tree_ops/glsl/UseInterfaceBlockFields.cpp
        ];

        if ( $ctx->is_apple ) {
            push @angle_srcs, qw[
                src/compiler/translator/tree_ops/glsl/apple/AddAndTrueToLoopCondition.cpp
                src/compiler/translator/tree_ops/glsl/apple/RewriteDoWhile.cpp
                src/compiler/translator/tree_ops/glsl/apple/RewriteRowMajorMatrices.cpp
                src/compiler/translator/tree_ops/glsl/apple/RewriteUnaryMinusOperatorFloat.cpp
                src/compiler/translator/tree_ops/glsl/apple/UnfoldShortCircuitAST.cpp
            ];
        }
    }
    if ( $ctx->option('enable_essl') ) {
        push @angle_defs, 'ANGLE_ENABLE_ESSL';
        push @angle_srcs, qw[
            src/compiler/translator/glsl/OutputESSL.cpp
            src/compiler/translator/glsl/TranslatorESSL.cpp
        ];
    }
    if ( $ctx->option('enable_hlsl') ) {
        push @angle_defs, 'ANGLE_ENABLE_HLSL';
        push @angle_srcs, qw[
            src/compiler/translator/hlsl/ASTMetadataHLSL.cpp
            src/compiler/translator/hlsl/AtomicCounterFunctionHLSL.cpp
            src/compiler/translator/hlsl/BuiltInFunctionEmulatorHLSL.cpp
            src/compiler/translator/hlsl/ImageFunctionHLSL.cpp
            src/compiler/translator/hlsl/OutputHLSL.cpp
            src/compiler/translator/hlsl/ResourcesHLSL.cpp
            src/compiler/translator/hlsl/ShaderStorageBlockFunctionHLSL.cpp
            src/compiler/translator/hlsl/ShaderStorageBlockOutputHLSL.cpp
            src/compiler/translator/hlsl/StructureHLSL.cpp
            src/compiler/translator/hlsl/TextureFunctionHLSL.cpp
            src/compiler/translator/hlsl/TranslatorHLSL.cpp
            src/compiler/translator/hlsl/UtilsHLSL.cpp
            src/compiler/translator/hlsl/blocklayoutHLSL.cpp
            src/compiler/translator/hlsl/emulated_builtin_functions_hlsl_autogen.cpp
            src/compiler/translator/tree_ops/hlsl/AddDefaultReturnStatements.cpp
            src/compiler/translator/tree_ops/hlsl/AggregateAssignArraysInSSBOs.cpp
            src/compiler/translator/tree_ops/hlsl/AggregateAssignStructsInSSBOs.cpp
            src/compiler/translator/tree_ops/hlsl/ArrayReturnValueToOutParameter.cpp
            src/compiler/translator/tree_ops/hlsl/BreakVariableAliasingInInnerLoops.cpp
            src/compiler/translator/tree_ops/hlsl/ExpandIntegerPowExpressions.cpp
            src/compiler/translator/tree_ops/hlsl/RecordUniformBlocksWithLargeArrayMember.cpp
            src/compiler/translator/tree_ops/hlsl/RemoveSwitchFallThrough.cpp
            src/compiler/translator/tree_ops/hlsl/RewriteAtomicFunctionExpressions.cpp
            src/compiler/translator/tree_ops/hlsl/RewriteElseBlocks.cpp
            src/compiler/translator/tree_ops/hlsl/RewriteExpressionsWithShaderStorageBlock.cpp
            src/compiler/translator/tree_ops/hlsl/RewriteUnaryMinusOperatorInt.cpp
            src/compiler/translator/tree_ops/hlsl/SeparateArrayConstructorStatements.cpp
            src/compiler/translator/tree_ops/hlsl/SeparateArrayInitialization.cpp
            src/compiler/translator/tree_ops/hlsl/SeparateExpressionsReturningArrays.cpp
            src/compiler/translator/tree_ops/hlsl/UnfoldShortCircuitToIf.cpp
            src/compiler/translator/tree_ops/hlsl/WrapSwitchStatementsInBlocks.cpp
        ];
    }
    if ( $ctx->is_windows ) {
        my $d3d9  = $ctx->option('enable_d3d9');
        my $d3d11 = $ctx->option('enable_d3d11');
        if ( $d3d9 || $d3d11 ) {
            push @angle_defs, 'ANGLE_PRELOADED_D3DCOMPILER_MODULE_NAMES={ "d3dcompiler_47.dll", "d3dcompiler_46.dll", "d3dcompiler_43.dll" }';
            push @angle_srcs, qw[
                src/libANGLE/renderer/d3d/BufferD3D.cpp
                src/libANGLE/renderer/d3d/CompilerD3D.cpp
                src/libANGLE/renderer/d3d/DeviceD3D.cpp
                src/libANGLE/renderer/d3d/DisplayD3D.cpp
                src/libANGLE/renderer/d3d/DynamicHLSL.cpp
                src/libANGLE/renderer/d3d/DynamicImage2DHLSL.cpp
                src/libANGLE/renderer/d3d/EGLImageD3D.cpp
                src/libANGLE/renderer/d3d/FramebufferD3D.cpp
                src/libANGLE/renderer/d3d/HLSLCompiler.cpp
                src/libANGLE/renderer/d3d/ImageD3D.cpp
                src/libANGLE/renderer/d3d/IndexBuffer.cpp
                src/libANGLE/renderer/d3d/IndexDataManager.cpp
                src/libANGLE/renderer/d3d/NativeWindowD3D.cpp
                src/libANGLE/renderer/d3d/ProgramD3D.cpp
                src/libANGLE/renderer/d3d/ProgramExecutableD3D.cpp
                src/libANGLE/renderer/d3d/RenderTargetD3D.cpp
                src/libANGLE/renderer/d3d/RenderbufferD3D.cpp
                src/libANGLE/renderer/d3d/RendererD3D.cpp
                src/libANGLE/renderer/d3d/ShaderD3D.cpp
                src/libANGLE/renderer/d3d/ShaderExecutableD3D.cpp
                src/libANGLE/renderer/d3d/SurfaceD3D.cpp
                src/libANGLE/renderer/d3d/SwapChainD3D.cpp
                src/libANGLE/renderer/d3d/TextureD3D.cpp
                src/libANGLE/renderer/d3d/VertexBuffer.cpp
                src/libANGLE/renderer/d3d/VertexDataManager.cpp
                src/libANGLE/renderer/d3d/driver_utils_d3d.cpp
            ];
        }
        if ( $d3d9 || $d3d11 || $ctx->option('enable_gl') ) {
            push @angle_srcs, qw[
                src/libANGLE/renderer/dxgi_format_map_autogen.cpp
                src/libANGLE/renderer/dxgi_support_table_autogen.cpp
                src/libANGLE/renderer/d3d_format.cpp
            ];
        }
        if ($d3d9) {
            push @angle_defs,  'ANGLE_ENABLE_D3D9';
            push @angle_links, 'd3d9', ( $ctx->is_msvc ? 'delayimp' : () );
            push @angle_ld,    '/DELAYLOAD:d3d9.dll' if $ctx->is_msvc;
            push @angle_srcs, qw[
                src/libANGLE/renderer/d3d/d3d9/Blit9.cpp
                src/libANGLE/renderer/d3d/d3d9/Buffer9.cpp
                src/libANGLE/renderer/d3d/d3d9/Context9.cpp
                src/libANGLE/renderer/d3d/d3d9/DebugAnnotator9.cpp
                src/libANGLE/renderer/d3d/d3d9/Fence9.cpp
                src/libANGLE/renderer/d3d/d3d9/Framebuffer9.cpp
                src/libANGLE/renderer/d3d/d3d9/Image9.cpp
                src/libANGLE/renderer/d3d/d3d9/IndexBuffer9.cpp
                src/libANGLE/renderer/d3d/d3d9/NativeWindow9.cpp
                src/libANGLE/renderer/d3d/d3d9/Query9.cpp
                src/libANGLE/renderer/d3d/d3d9/RenderTarget9.cpp
                src/libANGLE/renderer/d3d/d3d9/Renderer9.cpp
                src/libANGLE/renderer/d3d/d3d9/ShaderExecutable9.cpp
                src/libANGLE/renderer/d3d/d3d9/StateManager9.cpp
                src/libANGLE/renderer/d3d/d3d9/SwapChain9.cpp
                src/libANGLE/renderer/d3d/d3d9/TextureStorage9.cpp
                src/libANGLE/renderer/d3d/d3d9/VertexBuffer9.cpp
                src/libANGLE/renderer/d3d/d3d9/VertexDeclarationCache.cpp
                src/libANGLE/renderer/d3d/d3d9/formatutils9.cpp
                src/libANGLE/renderer/d3d/d3d9/renderer9_utils.cpp
            ];
        }
        if ($d3d11) {
            push @angle_defs, 'ANGLE_ENABLE_D3D11', 'ANGLE_ENABLE_D3D11_COMPOSITOR_NATIVE_WINDOW';
            push @angle_links, 'dxguid';
            push @angle_srcs, qw[
                src/libANGLE/renderer/d3d/d3d11/Blit11.cpp
                src/libANGLE/renderer/d3d/d3d11/Buffer11.cpp
                src/libANGLE/renderer/d3d/d3d11/Clear11.cpp
                src/libANGLE/renderer/d3d/d3d11/Context11.cpp
                src/libANGLE/renderer/d3d/d3d11/DebugAnnotator11.cpp
                src/libANGLE/renderer/d3d/d3d11/ExternalImageSiblingImpl11.cpp
                src/libANGLE/renderer/d3d/d3d11/Fence11.cpp
                src/libANGLE/renderer/d3d/d3d11/Framebuffer11.cpp
                src/libANGLE/renderer/d3d/d3d11/Image11.cpp
                src/libANGLE/renderer/d3d/d3d11/IndexBuffer11.cpp
                src/libANGLE/renderer/d3d/d3d11/InputLayoutCache.cpp
                src/libANGLE/renderer/d3d/d3d11/MappedSubresourceVerifier11.cpp
                src/libANGLE/renderer/d3d/d3d11/PixelTransfer11.cpp
                src/libANGLE/renderer/d3d/d3d11/Program11.cpp
                src/libANGLE/renderer/d3d/d3d11/ProgramPipeline11.cpp
                src/libANGLE/renderer/d3d/d3d11/Query11.cpp
                src/libANGLE/renderer/d3d/d3d11/RenderStateCache.cpp
                src/libANGLE/renderer/d3d/d3d11/RenderTarget11.cpp
                src/libANGLE/renderer/d3d/d3d11/Renderer11.cpp
                src/libANGLE/renderer/d3d/d3d11/ResourceManager11.cpp
                src/libANGLE/renderer/d3d/d3d11/ShaderExecutable11.cpp
                src/libANGLE/renderer/d3d/d3d11/StateManager11.cpp
                src/libANGLE/renderer/d3d/d3d11/StreamProducerD3DTexture.cpp
                src/libANGLE/renderer/d3d/d3d11/SwapChain11.cpp
                src/libANGLE/renderer/d3d/d3d11/TextureStorage11.cpp
                src/libANGLE/renderer/d3d/d3d11/TransformFeedback11.cpp
                src/libANGLE/renderer/d3d/d3d11/Trim11.cpp
                src/libANGLE/renderer/d3d/d3d11/VertexArray11.cpp
                src/libANGLE/renderer/d3d/d3d11/VertexBuffer11.cpp
                src/libANGLE/renderer/d3d/d3d11/formatutils11.cpp
                src/libANGLE/renderer/d3d/d3d11/renderer11_utils.cpp
                src/libANGLE/renderer/d3d/d3d11/texture_format_table.cpp
                src/libANGLE/renderer/d3d/d3d11/texture_format_table_autogen.cpp
                src/libANGLE/renderer/d3d/d3d11/win32/NativeWindow11Win32.cpp
                src/libANGLE/renderer/d3d/d3d11/converged/CompositorNativeWindow11.cpp
            ];
        }
    }
    if ( $ctx->option('enable_gl') ) {
        push @angle_defs, 'ANGLE_ENABLE_OPENGL', 'ANGLE_ENABLE_OPENGL_NULL';
        push @angle_srcs, qw[
            src/libANGLE/renderer/gl/BlitGL.cpp
            src/libANGLE/renderer/gl/BufferGL.cpp
            src/libANGLE/renderer/gl/ClearMultiviewGL.cpp
            src/libANGLE/renderer/gl/CompilerGL.cpp
            src/libANGLE/renderer/gl/ContextGL.cpp
            src/libANGLE/renderer/gl/DispatchTableGL_autogen.cpp
            src/libANGLE/renderer/gl/DisplayGL.cpp
            src/libANGLE/renderer/gl/FenceNVGL.cpp
            src/libANGLE/renderer/gl/FramebufferGL.cpp
            src/libANGLE/renderer/gl/FunctionsGL.cpp
            src/libANGLE/renderer/gl/ImageGL.cpp
            src/libANGLE/renderer/gl/MemoryObjectGL.cpp
            src/libANGLE/renderer/gl/PLSProgramCache.cpp
            src/libANGLE/renderer/gl/ProgramExecutableGL.cpp
            src/libANGLE/renderer/gl/ProgramGL.cpp
            src/libANGLE/renderer/gl/ProgramPipelineGL.cpp
            src/libANGLE/renderer/gl/QueryGL.cpp
            src/libANGLE/renderer/gl/RenderbufferGL.cpp
            src/libANGLE/renderer/gl/RendererGL.cpp
            src/libANGLE/renderer/gl/SamplerGL.cpp
            src/libANGLE/renderer/gl/SemaphoreGL.cpp
            src/libANGLE/renderer/gl/ShaderGL.cpp
            src/libANGLE/renderer/gl/StateManagerGL.cpp
            src/libANGLE/renderer/gl/SurfaceGL.cpp
            src/libANGLE/renderer/gl/SyncGL.cpp
            src/libANGLE/renderer/gl/TextureGL.cpp
            src/libANGLE/renderer/gl/TransformFeedbackGL.cpp
            src/libANGLE/renderer/gl/VertexArrayGL.cpp
            src/libANGLE/renderer/gl/formatutilsgl.cpp
            src/libANGLE/renderer/gl/renderergl_utils.cpp
            src/libANGLE/renderer/gl/null_functions.cpp
        ];

        if ( $ctx->is_windows ) {
            push @angle_srcs, qw[
                src/libANGLE/renderer/gl/wgl/ContextWGL.cpp
                src/libANGLE/renderer/gl/wgl/D3DTextureSurfaceWGL.cpp
                src/libANGLE/renderer/gl/wgl/DXGISwapChainWindowSurfaceWGL.cpp
                src/libANGLE/renderer/gl/wgl/DisplayWGL.cpp
                src/libANGLE/renderer/gl/wgl/FunctionsWGL.cpp
                src/libANGLE/renderer/gl/wgl/PbufferSurfaceWGL.cpp
                src/libANGLE/renderer/gl/wgl/RendererWGL.cpp
                src/libANGLE/renderer/gl/wgl/WindowSurfaceWGL.cpp
                src/libANGLE/renderer/gl/wgl/wgl_utils.cpp
            ];
        }
        if ( $ctx->option('use_x11') ) {
            push @angle_srcs, qw[
                src/libANGLE/renderer/gl/glx/DisplayGLX.cpp
                src/libANGLE/renderer/gl/glx/FunctionsGLX.cpp
                src/libANGLE/renderer/gl/glx/PbufferSurfaceGLX.cpp
                src/libANGLE/renderer/gl/glx/PixmapSurfaceGLX.cpp
                src/libANGLE/renderer/gl/glx/WindowSurfaceGLX.cpp
                src/libANGLE/renderer/gl/glx/glx_utils.cpp
            ];
        }
        if ( $ctx->is_linux || $ctx->is_android ) {
            push @angle_srcs, qw[
                src/libANGLE/renderer/gl/egl/ContextEGL.cpp
                src/libANGLE/renderer/gl/egl/DeviceEGL.cpp
                src/libANGLE/renderer/gl/egl/DisplayEGL.cpp
                src/libANGLE/renderer/gl/egl/DmaBufImageSiblingEGL.cpp
                src/libANGLE/renderer/gl/egl/FunctionsEGL.cpp
                src/libANGLE/renderer/gl/egl/FunctionsEGLDL.cpp
                src/libANGLE/renderer/gl/egl/ImageEGL.cpp
                src/libANGLE/renderer/gl/egl/PbufferSurfaceEGL.cpp
                src/libANGLE/renderer/gl/egl/RendererEGL.cpp
                src/libANGLE/renderer/gl/egl/SurfaceEGL.cpp
                src/libANGLE/renderer/gl/egl/SyncEGL.cpp
                src/libANGLE/renderer/gl/egl/WindowSurfaceEGL.cpp
                src/libANGLE/renderer/gl/egl/egl_utils.cpp
                src/common/linux/dma_buf_utils.cpp
            ];
        }
        if ( $ctx->is_android ) {
            push @angle_srcs, qw[
                src/libANGLE/renderer/gl/egl/android/DisplayAndroid.cpp
                src/libANGLE/renderer/gl/egl/android/NativeBufferImageSiblingAndroid.cpp
            ];
        }
        if ( $ctx->option('enable_cgl') ) {
            push @angle_defs, 'GL_SILENCE_DEPRECATION', 'ANGLE_ENABLE_CGL';
            push @angle_srcs, qw[
                src/libANGLE/renderer/gl/cgl/ContextCGL.cpp
                src/libANGLE/renderer/gl/cgl/DeviceCGL.cpp
                src/libANGLE/renderer/gl/cgl/DisplayCGL.mm
                src/libANGLE/renderer/gl/cgl/IOSurfaceSurfaceCGL.cpp
                src/libANGLE/renderer/gl/cgl/PbufferSurfaceCGL.cpp
                src/libANGLE/renderer/gl/cgl/WindowSurfaceCGL.mm
            ];
            push @angle_links, '-framework OpenGL' if $ctx->is_plat('macosx');
        }
        if ( $ctx->option('enable_eagl') ) {
            push @angle_defs, 'GL_SILENCE_DEPRECATION', 'ANGLE_ENABLE_EAGL';
            push @angle_srcs, qw[
                src/libANGLE/renderer/gl/eagl/ContextEAGL.cpp
                src/libANGLE/renderer/gl/eagl/DeviceEAGL.cpp
                src/libANGLE/renderer/gl/eagl/DisplayEAGL.mm
                src/libANGLE/renderer/gl/eagl/FunctionsEAGL.mm
                src/libANGLE/renderer/gl/eagl/IOSurfaceSurfaceEAGL.mm
                src/libANGLE/renderer/gl/eagl/PbufferSurfaceEAGL.cpp
                src/libANGLE/renderer/gl/eagl/WindowSurfaceEAGL.mm
            ];
            push @angle_links, '-framework OpenGLES' if $ctx->is_apple;
        }
        if ( $ctx->is_apple ) {
            push @angle_links, '-framework IOSurface', '-framework QuartzCore';
            push @angle_links, '-framework Cocoa' if $ctx->is_plat('macosx');
        }
    }
    if ( $ctx->option('enable_gl_desktop') ) {
        push @angle_defs, 'ANGLE_ENABLE_GL_DESKTOP_BACKEND';
        push @angle_srcs, qw[
            src/compiler/translator/ImmutableString_autogen.cpp
            src/compiler/translator/SymbolTable_autogen.cpp
        ];
        push @angle_links, 'opengl32' if $ctx->is_windows;
    }
    else {
        push @angle_srcs, qw[
            src/compiler/translator/ImmutableString_ESSL_autogen.cpp
            src/compiler/translator/SymbolTable_ESSL_autogen.cpp
        ];
    }
    if ( $ctx->option('enable_metal') ) {
        push @angle_defs,  'ANGLE_ENABLE_METAL';
        push @angle_links, '-framework Metal';
        push @angle_srcs, qw[
            src/libANGLE/renderer/metal/BufferMtl.mm
            src/libANGLE/renderer/metal/CompilerMtl.mm
            src/libANGLE/renderer/metal/ContextMtl.mm
            src/libANGLE/renderer/metal/DeviceMtl.mm
            src/libANGLE/renderer/metal/DisplayMtl.mm
            src/libANGLE/renderer/metal/FrameBufferMtl.mm
            src/libANGLE/renderer/metal/IOSurfaceSurfaceMtl.mm
            src/libANGLE/renderer/metal/ImageMtl.mm
            src/libANGLE/renderer/metal/ProgramExecutableMtl.mm
            src/libANGLE/renderer/metal/ProgramMtl.mm
            src/libANGLE/renderer/metal/ProvokingVertexHelper.mm
            src/libANGLE/renderer/metal/QueryMtl.mm
            src/libANGLE/renderer/metal/RenderBufferMtl.mm
            src/libANGLE/renderer/metal/RenderTargetMtl.mm
            src/libANGLE/renderer/metal/SamplerMtl.mm
            src/libANGLE/renderer/metal/ShaderMtl.mm
            src/libANGLE/renderer/metal/SurfaceMtl.mm
            src/libANGLE/renderer/metal/SyncMtl.mm
            src/libANGLE/renderer/metal/TextureMtl.mm
            src/libANGLE/renderer/metal/TransformFeedbackMtl.mm
            src/libANGLE/renderer/metal/VertexArrayMtl.mm
            src/libANGLE/renderer/metal/blocklayoutMetal.cpp
            src/libANGLE/renderer/metal/mtl_buffer_manager.mm
            src/libANGLE/renderer/metal/mtl_buffer_pool.mm
            src/libANGLE/renderer/metal/mtl_command_buffer.mm
            src/libANGLE/renderer/metal/mtl_common.mm
            src/libANGLE/renderer/metal/mtl_context_device.mm
            src/libANGLE/renderer/metal/mtl_format_table_autogen.mm
            src/libANGLE/renderer/metal/mtl_format_utils.mm
            src/libANGLE/renderer/metal/mtl_library_cache.mm
            src/libANGLE/renderer/metal/mtl_msl_utils.mm
            src/libANGLE/renderer/metal/mtl_occlusion_query_pool.mm
            src/libANGLE/renderer/metal/mtl_pipeline_cache.mm
            src/libANGLE/renderer/metal/mtl_render_utils.mm
            src/libANGLE/renderer/metal/mtl_resources.mm
            src/libANGLE/renderer/metal/mtl_state_cache.mm
            src/libANGLE/renderer/metal/mtl_utils.mm
            src/libANGLE/renderer/metal/process.cpp
            src/libANGLE/renderer/metal/renderermtl_utils.cpp
            src/compiler/translator/msl/AstHelpers.cpp
            src/compiler/translator/msl/ConstantNames.cpp
            src/compiler/translator/msl/DiscoverDependentFunctions.cpp
            src/compiler/translator/msl/DiscoverEnclosingFunctionTraverser.cpp
            src/compiler/translator/msl/DriverUniformMetal.cpp
            src/compiler/translator/msl/EmitMetal.cpp
            src/compiler/translator/msl/IdGen.cpp
            src/compiler/translator/msl/IntermRebuild.cpp
            src/compiler/translator/msl/Layout.cpp
            src/compiler/translator/msl/MapFunctionsToDefinitions.cpp
            src/compiler/translator/msl/MapSymbols.cpp
            src/compiler/translator/msl/ModifyStruct.cpp
            src/compiler/translator/msl/Name.cpp
            src/compiler/translator/msl/Pipeline.cpp
            src/compiler/translator/msl/ProgramPrelude.cpp
            src/compiler/translator/msl/RewritePipelines.cpp
            src/compiler/translator/msl/SymbolEnv.cpp
            src/compiler/translator/msl/ToposortStructs.cpp
            src/compiler/translator/msl/TranslatorMSL.cpp
            src/compiler/translator/msl/UtilsMSL.cpp
            src/compiler/translator/tree_ops/msl/AddExplicitTypeCasts.cpp
            src/compiler/translator/tree_ops/msl/ConvertUnsupportedConstructorsToFunctionCalls.cpp
            src/compiler/translator/tree_ops/msl/FixTypeConstructors.cpp
            src/compiler/translator/tree_ops/msl/GuardFragDepthWrite.cpp
            src/compiler/translator/tree_ops/msl/HoistConstants.cpp
            src/compiler/translator/tree_ops/msl/IntroduceVertexIndexID.cpp
            src/compiler/translator/tree_ops/msl/NameEmbeddedUniformStructsMetal.cpp
            src/compiler/translator/tree_ops/msl/ReduceInterfaceBlocks.cpp
            src/compiler/translator/tree_ops/msl/RewriteCaseDeclarations.cpp
            src/compiler/translator/tree_ops/msl/RewriteInterpolants.cpp
            src/compiler/translator/tree_ops/msl/RewriteOutArgs.cpp
            src/compiler/translator/tree_ops/msl/RewriteUnaddressableReferences.cpp
            src/compiler/translator/tree_ops/msl/SeparateCompoundExpressions.cpp
            src/compiler/translator/tree_ops/msl/SeparateCompoundStructDeclarations.cpp
            src/compiler/translator/tree_ops/msl/TransposeRowMajorMatrices.cpp
            src/compiler/translator/tree_ops/msl/WrapMain.cpp
        ];
    }
    if ( $ctx->option('enable_vulkan') ) {
        push @angle_defs, 'ANGLE_ENABLE_VULKAN';
        push @angle_srcs, qw[
            src/libANGLE/renderer/vulkan/AllocatorHelperPool.cpp
            src/libANGLE/renderer/vulkan/AllocatorHelperRing.cpp
            src/libANGLE/renderer/vulkan/BufferVk.cpp
            src/libANGLE/renderer/vulkan/CommandProcessor.cpp
            src/libANGLE/renderer/vulkan/CompilerVk.cpp
            src/libANGLE/renderer/vulkan/ContextVk.cpp
            src/libANGLE/renderer/vulkan/DebugAnnotatorVk.cpp
            src/libANGLE/renderer/vulkan/DeviceVk.cpp
            src/libANGLE/renderer/vulkan/DisplayVk.cpp
            src/libANGLE/renderer/vulkan/FenceNVVk.cpp
            src/libANGLE/renderer/vulkan/FramebufferVk.cpp
            src/libANGLE/renderer/vulkan/ImageVk.cpp
            src/libANGLE/renderer/vulkan/MemoryObjectVk.cpp
            src/libANGLE/renderer/vulkan/MemoryTracking.cpp
            src/libANGLE/renderer/vulkan/OverlayVk.cpp
            src/libANGLE/renderer/vulkan/PersistentCommandPool.cpp
            src/libANGLE/renderer/vulkan/ProgramExecutableVk.cpp
            src/libANGLE/renderer/vulkan/ProgramPipelineVk.cpp
            src/libANGLE/renderer/vulkan/ProgramVk.cpp
            src/libANGLE/renderer/vulkan/QueryVk.cpp
            src/libANGLE/renderer/vulkan/RenderTargetVk.cpp
            src/libANGLE/renderer/vulkan/RenderbufferVk.cpp
            src/libANGLE/renderer/vulkan/RendererVk.cpp
            src/libANGLE/renderer/vulkan/ResourceVk.cpp
            src/libANGLE/renderer/vulkan/SamplerVk.cpp
            src/libANGLE/renderer/vulkan/SecondaryCommandBuffer.cpp
            src/libANGLE/renderer/vulkan/SecondaryCommandPool.cpp
            src/libANGLE/renderer/vulkan/SemaphoreVk.cpp
            src/libANGLE/renderer/vulkan/ShaderInterfaceVariableInfoMap.cpp
            src/libANGLE/renderer/vulkan/ShaderVk.cpp
            src/libANGLE/renderer/vulkan/ShareGroupVk.cpp
            src/libANGLE/renderer/vulkan/Suballocation.cpp
            src/libANGLE/renderer/vulkan/SurfaceVk.cpp
            src/libANGLE/renderer/vulkan/SyncVk.cpp
            src/libANGLE/renderer/vulkan/TextureVk.cpp
            src/libANGLE/renderer/vulkan/TransformFeedbackVk.cpp
            src/libANGLE/renderer/vulkan/UtilsVk.cpp
            src/libANGLE/renderer/vulkan/VertexArrayVk.cpp
            src/libANGLE/renderer/vulkan/VkImageImageSiblingVk.cpp
            src/libANGLE/renderer/vulkan/VulkanSecondaryCommandBuffer.cpp
            src/libANGLE/renderer/vulkan/android/vk_android_utils.cpp
            src/libANGLE/renderer/vulkan/spv_utils.cpp
            src/libANGLE/renderer/vulkan/vk_cache_utils.cpp
            src/libANGLE/renderer/vulkan/vk_caps_utils.cpp
            src/libANGLE/renderer/vulkan/vk_format_table_autogen.cpp
            src/libANGLE/renderer/vulkan/vk_format_utils.cpp
            src/libANGLE/renderer/vulkan/vk_helpers.cpp
            src/libANGLE/renderer/vulkan/vk_internal_shaders_autogen.cpp
            src/libANGLE/renderer/vulkan/vk_mandatory_format_support_table_autogen.cpp
            src/libANGLE/renderer/vulkan/vk_utils.cpp
            src/compiler/translator/spirv/BuildSPIRV.cpp
            src/compiler/translator/spirv/BuiltinsWorkaround.cpp
            src/compiler/translator/spirv/OutputSPIRV.cpp
            src/compiler/translator/spirv/TranslatorSPIRV.cpp
            src/compiler/translator/tree_ops/spirv/EmulateAdvancedBlendEquations.cpp
            src/compiler/translator/tree_ops/spirv/EmulateDithering.cpp
            src/compiler/translator/tree_ops/spirv/EmulateFragColorData.cpp
            src/compiler/translator/tree_ops/spirv/EmulateFramebufferFetch.cpp
            src/compiler/translator/tree_ops/spirv/EmulateYUVBuiltIns.cpp
            src/compiler/translator/tree_ops/spirv/FlagSamplersWithTexelFetch.cpp
            src/compiler/translator/tree_ops/spirv/ReswizzleYUVOps.cpp
            src/compiler/translator/tree_ops/spirv/RewriteInterpolateAtOffset.cpp
            src/compiler/translator/tree_ops/spirv/RewriteR32fImages.cpp
        ];
    }
    push @angle_defs, ( $ctx->option('with_capture') ? 'ANGLE_CAPTURE_ENABLED=1' : 'ANGLE_CAPTURE_ENABLED=0' );

    # Dependency includes and link flags from Xeno deps
    my ( @dep_incs, @dep_lib_dirs, @dep_libs );
    for my $d ( $ctx->deps ) {
        push @dep_incs,     $d->include_dirs;
        push @dep_lib_dirs, $d->lib_dirs;
        push @dep_libs,     $d->link_flags_list( msvc => $ctx->is_msvc, os => $ctx->os, rpath => false );
    }
    if ( $ctx->is_windows ) {
        push @glesv2_srcs, qw[src/libGLESv2/libGLESv2.rc src/libGLESv2/libGLESv2_autogen.def];
        push @egl_srcs,    qw[src/libEGL/libEGL.rc src/libEGL/libEGL_autogen.def];
    }
    if ( $ctx->option('enable_cl') ) {
        push @glesv2_srcs, qw[
            src/libGLESv2/cl_dispatch_table.cpp
            src/libGLESv2/cl_stubs.cpp
            src/libGLESv2/entry_points_cl_autogen.cpp
            src/libGLESv2/entry_points_cl_utils.cpp
            src/libGLESv2/proc_table_cl_autogen.cpp
        ];
    }
    if ( $ctx->is_shared ) {
        push @egl_srcs, 'src/libEGL/egl_loader_autogen.cpp';
    }
    my @glesv2_defs = ( 'LIBGLESV2_IMPLEMENTATION', 'GL_GLES_PROTOTYPES=1', 'EGL_EGL_PROTOTYPES=1', 'GL_GLEXT_PROTOTYPES', 'EGL_EGLEXT_PROTOTYPES' );
    my @egl_defs    = ('LIBEGL_IMPLEMENTATION');
    if ( $ctx->is_shared ) {
        if ( $ctx->is_windows ) {
            push @glesv2_defs, 'GL_APICALL=', 'GL_API=';
            push @egl_defs,    'EGLAPI=',     'ANGLE_USE_EGL_LOADER';
        }
        else {
            push @glesv2_defs, 'GL_APICALL=__attribute__((visibility("default")))', 'GL_API=__attribute__((visibility("default")))';
            push @egl_defs,    'EGLAPI=__attribute__((visibility("default")))',     'ANGLE_USE_EGL_LOADER';
        }
    }

    # 4. Generate CMakeLists.txt
    my sub cm_quote (@items) {
        return join "\n    ", map {
            ( my $s = $_ ) =~ s{\\}{/}g;
            $s =~ s/"/\\"/g;
            qq{"$s"};
        } @items;
    }
    ( my $gen_cmake_inc = $gen_dir ) =~ s{\\}{/}g;
    my $lib_kind      = $ctx->is_shared  ? 'SHARED'    : 'STATIC';
    my $angle_outname = $ctx->is_windows ? 'libANGLE'  : 'ANGLE';
    my $gles_outname  = $ctx->is_windows ? 'libGLESv2' : $ctx->is_android ? 'GLESv2_angle' : 'GLESv2';
    my $egl_outname   = $ctx->is_windows ? 'libEGL'    : $ctx->is_android ? 'EGL_angle'    : 'EGL';
    my $prefix_prop   = $ctx->is_windows ? q{PREFIX ""}                                                     : '';
    my $objc_arc_off  = $ctx->is_apple   ? q{set(CMAKE_OBJCXX_FLAGS "${CMAKE_OBJCXX_FLAGS} -fno-objc-arc")} : '';
    my $cmake_txt     = <<"CMAKE";
cmake_minimum_required(VERSION 3.16)
project(angle VERSION 6288 LANGUAGES C CXX)

set(CMAKE_C_STANDARD 99)
set(CMAKE_C_STANDARD_REQUIRED ON)
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
$objc_arc_off

add_compile_definitions(
    @{[ cm_quote(@global_defs) ]}
)

add_library(ANGLE STATIC
    @{[ cm_quote(@angle_srcs) ]}
)
set_target_properties(ANGLE PROPERTIES OUTPUT_NAME "$angle_outname" $prefix_prop POSITION_INDEPENDENT_CODE ON)
target_include_directories(ANGLE PUBLIC
    "\${CMAKE_CURRENT_SOURCE_DIR}/src"
    "\${CMAKE_CURRENT_SOURCE_DIR}/include"
    "$gen_cmake_inc"
    "\${CMAKE_CURRENT_SOURCE_DIR}/src/common/base"
    "\${CMAKE_CURRENT_SOURCE_DIR}/src/common/third_party/xxhash"
    "\${CMAKE_CURRENT_SOURCE_DIR}/src/third_party/khronos"
    "\${CMAKE_CURRENT_SOURCE_DIR}/third_party/zlib/google"
    @{[ cm_quote(@dep_incs) ]}
)
target_compile_definitions(ANGLE PRIVATE
    @{[ cm_quote(@angle_defs) ]}
)
target_link_directories(ANGLE PUBLIC
    @{[ cm_quote(@dep_lib_dirs) ]}
)
target_link_libraries(ANGLE PUBLIC
    @{[ cm_quote(@dep_libs, @angle_links) ]}
)
target_link_options(ANGLE PUBLIC
    @{[ cm_quote(@angle_ld) ]}
)

add_library(GLESv2 $lib_kind
    @{[ cm_quote(@glesv2_srcs) ]}
)
set_target_properties(GLESv2 PROPERTIES OUTPUT_NAME "$gles_outname" $prefix_prop)
target_link_libraries(GLESv2 PRIVATE ANGLE)
target_include_directories(GLESv2 PUBLIC
    "\${CMAKE_CURRENT_SOURCE_DIR}/include"
    "\${CMAKE_CURRENT_SOURCE_DIR}/src"
    "$gen_cmake_inc"
)
target_compile_definitions(GLESv2 PRIVATE
    @{[ cm_quote(@glesv2_defs) ]}
)

add_library(EGL $lib_kind
    @{[ cm_quote(@egl_srcs) ]}
)
set_target_properties(EGL PROPERTIES OUTPUT_NAME "$egl_outname" $prefix_prop)
target_link_libraries(EGL PRIVATE GLESv2 ANGLE)
target_include_directories(EGL PUBLIC
    "\${CMAKE_CURRENT_SOURCE_DIR}/include"
    "\${CMAKE_CURRENT_SOURCE_DIR}/src"
    "$gen_cmake_inc"
)
target_compile_definitions(EGL PRIVATE
    @{[ cm_quote(@egl_defs) ]}
    [[ANGLE_DISPATCH_LIBRARY="libGLESv2"]]
)

install(TARGETS ANGLE GLESv2 EGL
    ARCHIVE DESTINATION lib
    LIBRARY DESTINATION lib
    RUNTIME DESTINATION bin
)
install(DIRECTORY "\${CMAKE_CURRENT_SOURCE_DIR}/include/"
    DESTINATION include
    FILES_MATCHING PATTERN "*.h" PATTERN "export.h" EXCLUDE
)
CMAKE
    Xeno::Util::write_text( File::Spec->catfile( $src, 'CMakeLists.txt' ), $cmake_txt );

    # 5. Build and stage via CMake
    $ctx->cmake_install;

    # 6. Windows shared build: copy d3dcompiler_47.dll if WindowsSdkDir is set
    if ( $ctx->is_windows && $ctx->is_shared && defined( $ENV{WindowsSdkDir} ) ) {
        my $win_arch = $ctx->is_arch('x64') ? 'x64' : $ctx->is_arch('a64') ? 'arm64' : 'x86';
        my $d3d_dll  = File::Spec->catfile( $ENV{WindowsSdkDir}, 'Redist', 'D3D', $win_arch, 'd3dcompiler_47.dll' );
        if ( -f $d3d_dll ) {
            my $bin = File::Spec->catdir( $ctx->stage_dir, 'bin' );
            make_path($bin);
            copy( $d3d_dll, File::Spec->catfile( $bin, 'd3dcompiler_47.dll' ) );
        }
    }
};
on_test sub ($ctx) {
    $ctx->check_cxxsnippets(
        <<'CPP',
#include <EGL/egl.h>
int main() {
    const char *ext = static_cast<const char *>(eglQueryString(EGL_NO_DISPLAY, EGL_EXTENSIONS));
    EGLint res = eglGetError();
    (void)ext;
    (void)res;
    return 0;
}
CPP
        cxxflags => ( $ctx->is_msvc ? '/std:c++17' : '-std=c++17' )
    );
};
