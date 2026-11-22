#!perl
# Divergence #12: [criteria] move to workspace <w> with workspace_auto_back_and_forth yes compares matched con ws vs focused ws
# i3: src/commands.c:335-337 | Sway: sway/commands/move.c:491-500
use strict;
use warnings;
use FindBin;
use lib "$FindBin::Bin/../lib";
use i3test i3_autostart => 0;
use ExtraTestHelpers;

{
    my $cfg = <<'EOT';
font -misc-fixed-medium-r-normal--13-120-75-75-C-70-iso10646-1
workspace_auto_back_and_forth yes
EOT
    my $pid = launch_with_config($cfg);

    my $wsB = fresh_workspace;
    my $w = open_window(name => 'W12');
    my $wb = open_window(name => 'W12b');
    my $wsA = fresh_workspace;
    my $y = open_window(name => 'Y12');
    my $wsC = fresh_workspace;
    my $z = open_window(name => 'Z12');
    cmd "[title=\"^W12\$\"] move to workspace $wsB";
    my $w_ws = find_win_con('W12', get_ws($wsB)) ? $wsB : (find_win_con('W12', get_ws($wsA)) ? $wsA : 'other');
    cmd "[title=\"^W12b\$\"] move to workspace $wsC";
    my $wb_ws = find_win_con('W12b', get_ws($wsA)) ? $wsA : (find_win_con('W12b', get_ws($wsC)) ? $wsC : 'other');
    diag("[#12] W12->wsB landed on $w_ws; W12b->wsC landed on $wb_ws (wsB=$wsB, wsA=$wsA prev, wsC=$wsC focused)");
    is($w_ws, $wsB, '[#12a] i3 compares target wsB against focused wsC (W12 stays on wsB instead of back_and_forth to prev wsA)');
    is($wb_ws, $wsA, '[#12b] i3 triggers back_and_forth when target matches focused wsC (W12b moves to prev wsA)');

    exit_gracefully($pid);
}

done_testing;
