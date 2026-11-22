#!perl
# Divergence #20a/c: Bare 'focus' succeeds in Sway (errors in i3); multi-match scratchpad [crit] focus shows all matches in Sway
# i3: src/commands.c:1443-1480 | Sway: sway/commands/focus.c:395-447, sway/commands.c:313-331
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
    my $t1 = open_window(name => 'T1');
    my $res_bare = cmd_result('focus');
    diag("[#20a] bare focus success=$res_bare->{success}");
    ok(!$res_bare->{success}, '[#20a] bare focus returns error in i3');

    my $ws3 = fresh_workspace;
    my $m1 = open_window(name => 'SPMATCH');
    cmd 'move scratchpad';
    my $m2 = open_window(name => 'SPMATCH');
    cmd 'move scratchpad';
    cmd '[title="^SPMATCH$"] focus';
    sync_with_i3;
    my $shown_on_ws3 = scalar(@{get_ws($ws3)->{floating_nodes} // []});
    diag("[#20c] floating windows shown on ws3: $shown_on_ws3");
    is($shown_on_ws3, 1, '[#20c] i3 breaks after showing first matching scratchpad window');

    exit_gracefully($pid);
}

done_testing;
