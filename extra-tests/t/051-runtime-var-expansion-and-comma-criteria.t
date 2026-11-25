#!perl
# Divergence #51: Runtime IPC $var expansion and comma-chaining with second [criteria]
# i3: src/commands_parser.c | Sway: sway/commands.c:240-292
use strict;
use warnings;
use FindBin;
use lib "$FindBin::Bin/../lib";
use i3test i3_autostart => 0;
use ExtraTestHelpers;

{
    my $cfg = <<'EOT';
font -misc-fixed-medium-r-normal--13-120-75-75-C-70-iso10646-1
set $wsvar49 custom_ws49
EOT
    my $pid = launch_with_config($cfg);

    my $ws = fresh_workspace;
    my $w = open_window(name => 'V51');
    cmd 'workspace $wsvar49';
    my $fws = focused_ws();
    diag("[#51a] after IPC 'workspace \$wsvar49': focused_ws=$fws");
    is($fws, '$wsvar49', '[#51a] i3 does not expand config $var in runtime IPC commands');

    cmd "workspace $ws";
    my $w2 = open_window(name => 'V51B');
    my $replies = cmd_results_all('[title="^V51$"] border pixel 4, [title="^V51B$"] border pixel 8');
    sync_with_i3;
    my $b2 = find_win_con('V51B')->{current_border_width};
    my $s0 = $replies->[0]->{success} // 0;
    my $s1 = $replies->[1] ? ($replies->[1]->{success} // 0) : 'undef';
    diag("[#51b] comma chain replies: r0=$s0 r1=$s1 V51B_bw=$b2");
    ok($s0 && $s1, '[#51b] i3 succeeds on both comma-chained [criteria] commands');
    is($b2, 8, '[#51b] second criteria applied V51B border 8');

    exit_gracefully($pid);
}

done_testing;
