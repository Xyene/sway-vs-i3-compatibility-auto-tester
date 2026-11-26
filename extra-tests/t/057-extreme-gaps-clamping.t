#!perl
# Divergence #57: Extreme gaps exceeding output width clamp to MIN_SANE_W in Sway vs 1px window in i3
# i3: src/gaps.c, src/render.c | Sway: sway/tree/workspace.c:1031-1046
use strict;
use warnings;
use FindBin;
use lib "$FindBin::Bin/../lib";
use i3test i3_autostart => 0;
use ExtraTestHelpers;

{
    my $cfg = <<'EOT';
font -misc-fixed-medium-r-normal--13-120-75-75-C-70-iso10646-1
fake-outputs 200x200+0+0
gaps outer 90
gaps inner 20
EOT
    my $pid = launch_with_config($cfg);

    my $ws = fresh_workspace(output => 0);
    my $a = open_window(name => 'EG57');
    sync_with_i3;
    my $r = find_win_con('EG57')->{rect};
    my $wr = find_win_con('EG57')->{window_rect};
    diag("[#57] extreme gaps (outer 90 + inner 20 on 200x200): con_rect=$r->{width}x$r->{height}+$r->{x}+$r->{y} win_rect=$wr->{width}x$wr->{height}+$wr->{x}+$wr->{y}");
    cmp_ok($wr->{width}, '<', 50, '[#57] i3 window_rect shrinks to 1px without Sway MIN_SANE_W=100 clamping (96px in Sway)');

    exit_gracefully($pid);
}

done_testing;
