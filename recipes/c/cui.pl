use v5.40;
use Xeno::Recipe;
name 'cui';
homepage 'https://github.com/yappologistic/CUI';
description 'Native UI components for C, with spring motion and full keyboard support';
license 'MIT';
driver 'cmake';
urls 'https://github.com/yappologistic/CUI/archive/refs/tags/$(version).tar.gz';
version 'v1.5.0' => '3fe33f12c12562c5b32998afe4334608083eed789d93617b06fe7461c32ea662';
requires_tool 'cmake';
requires 'libx11', when => { plat => 'linux' };
syslinks qw[dl m pthread], when => { plat => 'linux' };
frameworks qw[Cocoa QuartzCore OpenGL], when => { plat => 'macosx' };
syslinks qw[user32 gdi32 opengl32 shell32 imm32 dwmapi comdlg32 ole32 advapi32], when => { plat => [qw(windows mingw)] };
build sub ($ctx) {
    my @configs = (
        '-DCMAKE_BUILD_TYPE=' . ( $ctx->is_debug ? 'Debug' : 'Release' ), '-DCUI_BUILD_SHARED=' . ( $ctx->is_shared ? 'ON' : 'OFF' ),
        '-DCUI_BUILD_EXAMPLES=OFF',                                       '-DCUI_BUILD_TESTS=OFF',
        '-DCUI_WITH_APP=ON'
    );
    $ctx->cmake_install( \@configs );
};
test sub ($ctx) {
    $ctx->check_csnippets(<<'C');
#include <cui/cui.h>
#include <cui/cui_app.h>
int main(void) {
    void *fn = (void *)&cui_app_create;
    return fn ? 0 : 1;
}
C
};
