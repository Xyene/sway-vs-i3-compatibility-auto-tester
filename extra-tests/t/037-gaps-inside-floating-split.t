#!perl
# Divergence #37a: gaps inner is applied inside floating split containers in Sway vs disabled in i3
# i3: src/gaps.c:58-60 | Sway: sway/tree/arrange.c:54-68
use strict;
use warnings;
use FindBin;
use lib "$FindBin::Bin/../lib";
use i3test i3_autostart => 0;
use ExtraTestHelpers;

{
    my $cfg = <<'EOT';
font -misc-fixed-medium-r-normal--13-120-75-75-C-70-iso10646-1
gaps inner 20
EOT
    my $pid = launch_with_config($cfg);

    my $ws = fresh_workspace;
    my $anc = open_window(name => 'ANC37');
    my $a = open_window(name => 'GFA');
    cmd 'split v';
    my $b = open_window(name => 'GFB');
    cmd 'layout splith';
    cmd 'focus parent';
    cmd 'floating enable';
    cmd 'resize set 400 px 200 px';
    unmap_and_wait($anc);
    sync_with_i3;
    my $ra = find_win_con('GFA')->{rect};
    my $rb = find_win_con('GFB')->{rect};
    my $fgap = $rb->{x} - ($ra->{x} + $ra->{width});
    diag("[#37a] gap between GFA and GFB inside floating split (gaps inner 20): $fgap");
    is($fgap, 0, '[#37a] i3 disables inner gaps inside floating split containers');

    exit_gracefully($pid);
}

done_testing;
