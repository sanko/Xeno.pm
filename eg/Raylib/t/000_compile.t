use v5.40;
use Test2::V0;
#
use Raylib qw[:all];
#
ok defined &InitWindow,        'InitWindow exported';
ok defined &WindowShouldClose, 'WindowShouldClose exported';
ok defined &CloseWindow,       'CloseWindow exported';
ok defined &ClearBackground,   'ClearBackground exported';
ok defined &DrawText,          'DrawText exported';

# Verify struct marshalling for colors
my $col = rgba( 12, 34, 56, 78 );
is $col, { r => 12, g => 34, b => 56, a => 78 }, 'Color helper packs correct struct hash';
#
done_testing;
