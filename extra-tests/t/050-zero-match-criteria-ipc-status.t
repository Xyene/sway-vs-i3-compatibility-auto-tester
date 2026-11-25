#!perl
# Divergence #50: Criteria matching 0 containers returns success:true in i3 vs success:false in Sway
# i3: src/commands.c | Sway: sway/commands.c:308-310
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
    my $w = open_window(name => 'W50');
    my $res_kill = cmd_result('[title="^NONEXISTENT_50$"] kill');
    my $res_split = cmd_result('[title="^NONEXISTENT_50$"] split v');
    diag("[#50] 0-match kill success=$res_kill->{success}; 0-match split v success=$res_split->{success}");
    ok($res_kill->{success}, '[#50] i3 returns success:true for 0-match [crit] kill');
    ok($res_split->{success}, '[#50] i3 returns success:true for 0-match [crit] split v');

    exit_gracefully($pid);
}

done_testing;
