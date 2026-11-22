#!perl
# Divergence #7: Moving a split container to an empty workspace unwraps the split container in Sway
# i3: src/con.c:1424-1425 | Sway: sway/commands/move.c:228-230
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

    my $ws1 = fresh_workspace;
    my $ws2 = get_unused_workspace();
    my $a = open_window(name => 'A');
    cmd 'split v';
    my $b = open_window(name => 'B');
    cmd 'focus parent';
    cmd "move container to workspace $ws2";
    cmd "workspace $ws2";
    my $shape = ws_shape($ws2);
    diag("[#7] ws2 shape after move container: $shape");
    is(scalar(@{get_ws($ws2)->{nodes} // []}), 1, '[#7] split container wrapper preserved as 1 child of ws2');
    is(get_ws($ws2)->{nodes}->[0]->{layout}, 'splitv', '[#7] child container is splitv');

    exit_gracefully($pid);
}

done_testing;
