#!perl
# Divergence #9: move container to workspace while focused on workspace leaves floating windows behind in Sway
# i3: src/con.c:1335-1345 | Sway: sway/commands/move.c:435-441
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
    my $t = open_window(name => 'T');
    my $f = open_floating_window(name => 'F');
    cmd '[title="^T$"] focus';
    cmd 'focus parent';
    is(focused_node_info()->{type}, 'workspace', '[#9] setup: focused on workspace');
    my $res = cmd_result("move container to workspace $ws2");
    diag("[#9] move result success=" . ($res->{success} // 'undef') . " ws1=" . ws_shape($ws1, with_floating => 1) . " ws2=" . ws_shape($ws2, with_floating => 1));
    ok($res->{success}, '[#9] command succeeded');
    is(scalar(@{get_ws($ws2)->{floating_nodes} // []}), 1, '[#9] floating window moved to ws2 too');

    exit_gracefully($pid);
}

done_testing;
