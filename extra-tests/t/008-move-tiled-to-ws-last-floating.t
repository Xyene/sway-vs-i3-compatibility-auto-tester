#!perl
# Divergence #8: Moving tiled container to workspace whose last-focused window is floating attaches inside tiling split in Sway
# i3: src/con.c:1585, 1383-1387 | Sway: sway/commands/move.c:521-522, 581-582
use strict;
use warnings;
use FindBin;
use lib "$FindBin::Bin/../lib";
use i3test i3_autostart => 0;
use ExtraTestHelpers;

{
    my $cfg = <<'EOT';
font -misc-fixed-medium-r-normal--13-120-75-75-C-70-iso10646-1
EOT
    my $pid = launch_with_config($cfg);

    my $ws2 = fresh_workspace;
    my $a = open_window(name => 'A');
    my $b = open_window(name => 'B');
    cmd 'split v';
    my $c = open_window(name => 'C');
    cmd '[title="^B$"] focus';
    my $f = open_floating_window(name => 'F');
    my $ws1 = fresh_workspace;
    my $x = open_window(name => 'X');
    cmd "move container to workspace $ws2";
    my $shape = ws_shape($ws2, with_floating => 1);
    diag("[#8] ws2 shape after moving X: $shape");
    my $x_direct = grep { ($_->{name} // '') eq 'X' } @{get_ws($ws2)->{nodes} // []};
    ok($x_direct, '[#8] X attached at ws2 root level rather than inside V[B, C]');

    exit_gracefully($pid);
}

done_testing;
