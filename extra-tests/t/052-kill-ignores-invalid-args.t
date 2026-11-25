#!perl
# Divergence #52b: kill bogus_arg errors in i3 vs silently kills window and returns CMD_SUCCESS in Sway
# i3: src/commands.c:1213-1228 | Sway: sway/commands/kill.c:15-31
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
    my ($cd, $w) = open_disposable_window(name => 'KILLME');
    my $res = cmd_result('kill bogus_arg');
    sync_with_i3;
    my $alive = find_win_con('KILLME') ? 1 : 0;
    diag("[#52] 'kill bogus_arg': success=$res->{success} window_still_alive=$alive");
    ok(!$res->{success}, '[#52] i3 rejects invalid kill argument');
    ok($alive, '[#52] window not closed by invalid kill command');

    exit_gracefully($pid);
}

done_testing;
