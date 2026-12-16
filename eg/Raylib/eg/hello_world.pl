use v5.40;
use FindBin;
use lib "$FindBin::Bin/../lib";
use Raylib qw[:all];
#
SetTraceLogLevel(LOG_NONE);    # Silence all internal raylib startup/OpenGL spam
InitWindow( 800, 450, "raylib [core] example - basic window" );
SetTargetFPS(60);
#
while ( !WindowShouldClose() ) {
    BeginDrawing();
    ClearBackground(RAYWHITE);
    DrawText( "Hello, World from Perl + Raylib!",                190, 180, 20, DARKGRAY );
    DrawText( "Powered by Affix, Xeno, and Module::Build::Tiny", 190, 220, 20, GRAY );
    DrawFPS( 10, 10 );
    EndDrawing();
}
#
CloseWindow();
