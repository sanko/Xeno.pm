package Raylib;
use v5.40;
use experimental qw[builtin];
use Exporter     qw[import];
use Affix        qw[:all];
use Xeno         qw[receipt activate_env];
our $VERSION = '0.0.1';

# Resolve pre-installed raylib slot from Xeno::Store (installed by planner/xeno.pl)
our $RECEIPT = Xeno::receipt('raylib[+shared]');
Xeno::activate_env($RECEIPT);
my $dll = $RECEIPT->primary_shared_lib // ( grep {/\.(?:so(?:\.\d+)*|dylib|dll)\z/i} $RECEIPT->ffi_libs )[0]
    // die "Could not locate raylib dynamic library in " . ( $RECEIPT->prefix // 'store' ) . "\n";
my $lib = load_library($dll) // die "Failed to load native Raylib library from '$dll'\n";
typedef Color => Struct [ r => UChar, g => UChar, b => UChar, a => UChar ];

# Window & State
affix $lib, 'InitWindow',        [ Int, Int, String ] => Void;
affix $lib, 'WindowShouldClose', []                   => Bool;
affix $lib, 'CloseWindow',       []                   => Void;
affix $lib, 'IsWindowReady',     []                   => Bool;
affix $lib, 'SetTraceLogLevel',  [Int]                => Void;

# Timing & FPS
affix $lib, 'SetTargetFPS', [Int] => Void;
affix $lib, 'GetFPS',       []    => Int;

# Drawing Pipeline
affix $lib, 'BeginDrawing',    []          => Void;
affix $lib, 'EndDrawing',      []          => Void;
affix $lib, 'ClearBackground', [ Color() ] => Void;

# Shape & Text Drawing
affix $lib, 'DrawText',      [ String, Int, Int, Int, Color() ] => Void;
affix $lib, 'DrawFPS',       [ Int, Int ]                       => Void;
affix $lib, 'DrawRectangle', [ Int, Int, Int, Int, Color() ]    => Void;
affix $lib, 'DrawCircle',    [ Int, Int, Float, Color() ]       => Void;
sub rgba ( $r, $g, $b, $a = 255 ) { { r => $r, g => $g, b => $b, a => $a } }
sub rgb  ( $r, $g, $b )           { { r => $r, g => $g, b => $b, a => 255 } }
use constant {
    LOG_ALL     => 0,
    LOG_TRACE   => 1,
    LOG_DEBUG   => 2,
    LOG_INFO    => 3,
    LOG_WARNING => 4,
    LOG_ERROR   => 5,
    LOG_FATAL   => 6,
    LOG_NONE    => 7,
    RAYWHITE    => { r => 245, g => 245, b => 245, a => 255 },
    LIGHTGRAY   => { r => 200, g => 200, b => 200, a => 255 },
    GRAY        => { r => 130, g => 130, b => 130, a => 255 },
    DARKGRAY    => { r => 80,  g => 80,  b => 80,  a => 255 },
    YELLOW      => { r => 253, g => 249, b => 0,   a => 255 },
    GOLD        => { r => 255, g => 203, b => 0,   a => 255 },
    ORANGE      => { r => 255, g => 161, b => 0,   a => 255 },
    PINK        => { r => 255, g => 109, b => 194, a => 255 },
    RED         => { r => 230, g => 41,  b => 55,  a => 255 },
    MAROON      => { r => 190, g => 33,  b => 98,  a => 255 },
    GREEN       => { r => 0,   g => 228, b => 48,  a => 255 },
    LIME        => { r => 0,   g => 158, b => 47,  a => 255 },
    DARKGREEN   => { r => 0,   g => 117, b => 44,  a => 255 },
    SKYBLUE     => { r => 102, g => 191, b => 255, a => 255 },
    BLUE        => { r => 0,   g => 121, b => 241, a => 255 },
    DARKBLUE    => { r => 0,   g => 82,  b => 172, a => 255 },
    PURPLE      => { r => 200, g => 122, b => 255, a => 255 },
    VIOLET      => { r => 135, g => 60,  b => 190, a => 255 },
    DARKPURPLE  => { r => 112, g => 31,  b => 126, a => 255 },
    BEIGE       => { r => 211, g => 176, b => 131, a => 255 },
    BROWN       => { r => 127, g => 106, b => 79,  a => 255 },
    DARKBROWN   => { r => 76,  g => 63,  b => 47,  a => 255 },
    WHITE       => { r => 255, g => 255, b => 255, a => 255 },
    BLACK       => { r => 0,   g => 0,   b => 0,   a => 255 },
    BLANK       => { r => 0,   g => 0,   b => 0,   a => 0 },
    MAGENTA     => { r => 255, g => 0,   b => 255, a => 255 }
};
our @EXPORT_OK = qw[
    InitWindow WindowShouldClose CloseWindow IsWindowReady SetTraceLogLevel
    SetTargetFPS GetFPS BeginDrawing EndDrawing ClearBackground
    DrawText DrawFPS DrawRectangle DrawCircle rgba rgb Color
    LOG_ALL LOG_TRACE LOG_DEBUG LOG_INFO LOG_WARNING LOG_ERROR LOG_FATAL LOG_NONE
    RAYWHITE LIGHTGRAY GRAY DARKGRAY YELLOW GOLD ORANGE PINK
    RED MAROON GREEN LIME DARKGREEN SKYBLUE BLUE DARKBLUE
    PURPLE VIOLET DARKPURPLE BEIGE BROWN DARKBROWN WHITE BLACK
    BLANK MAGENTA
];
our %EXPORT_TAGS = (
    all    => \@EXPORT_OK,
    core   => [qw[InitWindow WindowShouldClose CloseWindow IsWindowReady SetTraceLogLevel SetTargetFPS GetFPS]],
    draw   => [qw[BeginDrawing EndDrawing ClearBackground DrawText DrawFPS DrawRectangle DrawCircle]],
    colors => [
        qw[
            rgba rgb Color RAYWHITE LIGHTGRAY GRAY DARKGRAY YELLOW GOLD ORANGE PINK
            RED MAROON GREEN LIME DARKGREEN SKYBLUE BLUE DARKBLUE
            PURPLE VIOLET DARKPURPLE BEIGE BROWN DARKBROWN WHITE BLACK
            BLANK MAGENTA
        ]
    ]
);
1;

=pod

=encoding utf-8

=head1 NAME

Raylib - Yeah...

=head1 SYNOPSIS

    use v5.40;
    use Raylib qw[:all];

    InitWindow(800, 450, "Hello, World!");
    SetTargetFPS(60);

    while (!WindowShouldClose()) {
        BeginDrawing();
            ClearBackground(RAYWHITE);
            DrawText("Congrats! You created your first window!", 190, 200, 20, LIGHTGRAY);
        EndDrawing();
    }

    CloseWindow();

=head1 DESCRIPTION

Todo

=cut
