#!perl
# Divergence #34: move position <x> <y> rejects completely off-output coordinates in i3 vs allows in Sway
# i3: src/floating.c:754-760 | Sway: sway/commands/move.c:885-914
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

    my $ws = fresh_workspace;
    my $f = open_floating_window(name => 'MP');
    cmd 'resize set 200 px 150 px';
    cmd 'move position 50 px 50 px';
    sync_with_i3;
    my $before = get_ws($ws)->{floating_nodes}->[0]->{rect};
    my $res = cmd_result('move position 5000 px 5000 px');
    sync_with_i3;
    my $after = get_ws($ws)->{floating_nodes}->[0]->{rect};
    diag("[#34] move position 5000 5000: success=$res->{success} pos=($after->{x},$after->{y})");
    ok(!$res->{success} || $after->{x} == $before->{x}, '[#34] i3 rejects moving floating window completely off-output');

    exit_gracefully($pid);
}

done_testing;
