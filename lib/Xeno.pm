use v5.40;
use Data::Dump;
use experimental 'class';

package Xeno v0.0.1 {

    class Xeno { }

    class Xeno::File { }

    class Xeno::Language {
    }

    class Xeno::Lanuage::ascendc : isa(Xeno::Language) { }

    class Xeno::Lanuage::asm : isa(Xeno::Language) { }

    class Xeno::Lanuage::cpp : isa(Xeno::Language) { }

    class Xeno::Lanuage::c : isa(Xeno::Language) { }

    class Xeno::Lanuage::csharp : isa(Xeno::Language) { }

    class Xeno::Lanuage::cuda : isa(Xeno::Language) { }

    class Xeno::Lanuage::dlang : isa(Xeno::Language) { }

    class Xeno::Lanuage::fortran : isa(Xeno::Language) { }

    class Xeno::Lanuage::golang : isa(Xeno::Language) { }

    class Xeno::Lanuage::kotlin : isa(Xeno::Language) { }

    class Xeno::Lanuage::msrc : isa(Xeno::Language) { }

    class Xeno::Lanuage::nim : isa(Xeno::Language) { }

    class Xeno::Lanuage::objcpp : isa(Xeno::Language) { }

    class Xeno::Lanuage::pascal : isa(Xeno::Language) { }

    class Xeno::Lanuage::rust : isa(Xeno::Language) { }

    class Xeno::Lanuage::swift : isa(Xeno::Language) { }

    class Xeno::Lanuage::zig : isa(Xeno::Language) { }

    class Xeno::Option {
        field $prompt : param;
        field $default : param = undef;
        method prompt() { }
    }

    class Xeno::Option::Bool { }

    class Xeno::Option::String { }

    class Xeno::Option::List { }
    #
    class Xeno::Tool { }

    class Xeno::Tool::autoconf : isa(Xeno::Tool) { }

    class Xeno::Tool::bazel : isa(Xeno::Tool) { }

    class Xeno::Tool::cmake : isa(Xeno::Tool) { }

    class Xeno::Tool::gn : isa(Xeno::Tool) { }

    class Xeno::Tool::jom : isa(Xeno::Tool) { }

    class Xeno::Tool::make : isa(Xeno::Tool) { }

    class Xeno::Tool::meson : isa(Xeno::Tool) { }

    class Xeno::Tool::msbuild : isa(Xeno::Tool) { }

    class Xeno::Tool::ninja : isa(Xeno::Tool) { }

    class Xeno::Tool::nmake : isa(Xeno::Tool) { }

    class Xeno::Tool::scons : isa(Xeno::Tool) { }

    class Xeno::Tool::xmake : isa(Xeno::Tool) { }

    class Xeno::Manager { }

    class Xeno::Manager::apt : isa(Xeno::Manager) { }

    class Xeno::Manager::brew : isa(Xeno::Manager) { }

    class Xeno::Manager::cargo : isa(Xeno::Manager) { }

    class Xeno::Manager::clib : isa(Xeno::Manager) { }

    class Xeno::Manager::cmake : isa(Xeno::Manager) { }

    class Xeno::Manager::conan : isa(Xeno::Manager) { }

    class Xeno::Manager::conda : isa(Xeno::Manager) { }

    class Xeno::Manager::chogo : isa(Xeno::Manager) { }

    class Xeno::Manager::dub : isa(Xeno::Manager) { }

    class Xeno::Manager::kotlin : isa(Xeno::Manager) { }

    class Xeno::Manager::nimble : isa(Xeno::Manager) { }

    class Xeno::Manager::nix : isa(Xeno::Manager) { }

    class Xeno::Manager::nuget : isa(Xeno::Manager) { }

    class Xeno::Manager::pacman : isa(Xeno::Manager) { }

    class Xeno::Manager::pkg : isa(Xeno::Manager) { }

    class Xeno::Manager::pkgconfig : isa(Xeno::Manager) { }

    class Xeno::Manager::portage : isa(Xeno::Manager) { }

    class Xeno::Manager::scoop : isa(Xeno::Manager) { }

    class Xeno::Manager::system : isa(Xeno::Manager) { }

    class Xeno::Manager::vcpkg : isa(Xeno::Manager) { }

    class Xeno::Manager::winget : isa(Xeno::Manager) { }

    class Xeno::Manager::xmake : isa(Xeno::Manager) { }

    class Xeno::Manager::yum : isa(Xeno::Manager) { }

    class Xeno::Manager::zypper : isa(Xeno::Manager) { }
}
