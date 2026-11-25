#!perl
# Divergence #40: opening assigned window on background ws whose focused node is a split container inserts as sibling in Sway vs descends in i3
# i3: src/manage.c | Sway: sway/tree/view.c
use strict;
use warnings;
use FindBin;
use lib "$FindBin::Bin/../lib";
use i3test i3_autostart => 0;
use ExtraTestHelpers;

{
    my $cfg = <<'EOT';
font -misc-fixed-medium-r-normal--13-120-75-75-C-70-iso10646-1
assign [title="^NEWONBG$"] ws_bg40
EOT
    my $pid = launch_with_config($cfg);

    cmd 'workspace ws_bg40';
    my $a = open_window(name => 'A40');
    my $b = open_window(name => 'B40');
    cmd 'split v';
    my $c = open_window(name => 'C40');
    cmd '[title="^B40$"] focus';
    cmd 'focus parent';
    is(focused_node_info()->{layout}, 'splitv', '[#40] setup: splitv container V is focused on ws_bg40');

    my $ws1 = fresh_workspace;
    my $keep = open_window(name => 'KEEP40');
    my $n = open_window(name => 'NEWONBG', dont_map => 1);
    $n->map;
    sync_with_i3;
    my $shape = ws_shape('ws_bg40');
    diag("[#40] ws_bg40 shape after opening assigned NEWONBG: $shape");
    my $top_has_new = grep { ($_->{name}//'') eq 'NEWONBG' } @{get_ws('ws_bg40')->{nodes} // []};
    ok(!$top_has_new, '[#40] i3 descends into focused split container V rather than inserting NEWONBG at top level');

    exit_gracefully($pid);
}

done_testing;
