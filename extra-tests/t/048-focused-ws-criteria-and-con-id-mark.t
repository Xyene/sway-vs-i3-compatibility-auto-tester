#!perl
# Divergence #48a/b: [workspace=__focused__] when non-view focused & [con_id=<split> con_mark=...] on unmarked split
# i3: src/match.c, src/commands.c:170-217 | Sway: sway/criteria.c:163-183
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
    my $a = open_window(name => 'WFA');
    my $b = open_window(name => 'WFB');
    cmd 'focus parent';
    my $res_wsf = cmd_result('[workspace="__focused__"] border pixel 6');
    sync_with_i3;
    my $ba = find_win_con('WFA')->{current_border_width};
    diag("[#48a] [workspace=__focused__] while focused on non-view: success=$res_wsf->{success} WFA_bw=$ba");
    ok($res_wsf->{success}, '[#48a] [workspace=__focused__] succeeds when focused on split/ws');
    is($ba, 6, '[#48a] WFA matched and got border 6');

    my $ws2 = fresh_workspace;
    my $anc = open_window(name => 'S48ANC');
    my $x = open_window(name => 'S48A');
    cmd 'split v';
    my $y = open_window(name => 'S48B');
    cmd 'focus parent';
    my $split_id = focused_node_info()->{id};
    cmd "[con_id=$split_id con_mark=\"no_such_mark\"] mark got_weird";
    sync_with_i3;
    my $sc = find_con(get_ws($ws2), sub { $_[0]->{id} == $split_id });
    diag("[#48b] unmarked split $split_id marks: @{$sc->{marks}//[]}");
    ok(scalar(grep { $_ eq 'got_weird' } @{$sc->{marks}//[]}), '[#48b] i3 skips empty marks_head check and matches unmarked split container');

    exit_gracefully($pid);
}

done_testing;
