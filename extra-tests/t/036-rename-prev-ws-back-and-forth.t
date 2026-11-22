#!perl
# Divergence #36b: renaming the previous workspace updates workspace back_and_forth target in i3 vs stale in Sway
# i3: src/commands.c:2171-2199 | Sway: sway/commands/rename.c:94-103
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
    my $w1 = open_window(name => 'R36B1');
    my $ws3 = fresh_workspace;
    my $w3 = open_window(name => 'R36B3');
    cmd "rename workspace \"$ws1\" to \"renamed_prev\"";
    cmd 'workspace back_and_forth';
    my $after = focused_ws();
    diag("[#36b] after rename prev ws ($ws1 -> renamed_prev) + back_and_forth: focused_ws=$after");
    is($after, 'renamed_prev', '[#36b] i3 updates previous_workspace_name to renamed_prev');

    exit_gracefully($pid);
}

done_testing;
