#!perl
# Divergence #30: Global fullscreen clears existing workspace fullscreen and focuses target from empty workspace in i3
# i3: src/con.c:1273-1292 | Sway: sway/tree/container.c:1255-1258, 1338-1344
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
    my $a = open_window(name => 'FSA');
    my $b = open_window(name => 'FSB');
    cmd '[title="^FSB$"] fullscreen enable';
    cmd '[title="^FSA$"] fullscreen enable global';
    cmd '[title="^FSA$"] fullscreen disable';
    my $b_fs = find_win_con('FSB')->{fullscreen_mode};
    diag("[#30a] FSB fullscreen_mode after FSA global fs -> disable: $b_fs");
    is($b_fs, 0, '[#30a] i3 cleared FSB workspace fullscreen when FSA went global');

    my $ws2 = fresh_workspace;
    cmd '[title="^FSA$"] fullscreen enable global';
    my $f = focused_node_info();
    diag("[#30b] from empty ws2 after [FSA] fullscreen enable global: focused=" . ($f->{name}//'undef') . " ws=" . ($f->{workspace}//'undef'));
    is($f->{name}, 'FSA', '[#30b] i3 focuses FSA from empty ws2');
    cmd '[title="^FSA$"] fullscreen disable';

    exit_gracefully($pid);
}

done_testing;
