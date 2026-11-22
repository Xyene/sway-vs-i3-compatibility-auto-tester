#!perl
# Divergence #10: Moving ancestor split container via criteria while child is focused follows child to target ws in Sway
# i3: src/con.c:1369-1371 | Sway: sway/commands/move.c:604-613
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
    my $c = open_window(name => 'C10');
    my $a = open_window(name => 'A10');
    cmd 'split v';
    my $b = open_window(name => 'B10');
    cmd 'focus parent';
    cmd 'mark mvtarget';
    cmd '[title="^A10$"] focus';
    diag("[#10] before criteria move: ws1=" . ws_shape($ws1, mark_focus => 1) . " focused_ws=" . focused_ws());
    cmd "[con_mark=^mvtarget\$] move to workspace $ws2";
    my $finfo = focused_node_info();
    diag("[#10] after criteria move: focused=" . ($finfo->{name}//'undef') . " focused_ws=" . ($finfo->{workspace}//'undef'));
    is($finfo->{workspace}, $ws1, '[#10] focus stays on ws1 when ancestor V is moved via criteria');

    exit_gracefully($pid);
}

done_testing;
