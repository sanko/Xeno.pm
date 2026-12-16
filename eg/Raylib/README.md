# NAME

Raylib - Yeah...

# SYNOPSIS

```perl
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
```

# DESCRIPTION

Todo
