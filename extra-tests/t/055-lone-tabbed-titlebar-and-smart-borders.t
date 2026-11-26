#!perl
# Divergence #55: Lone child of tabbed container hides titlebar in i3; hide_edge_borders none overwrites smart_borders on in i3
# i3: src/render.c, src/con.c | Sway: sway/tree/view.c, sway/commands/hide_edge_borders.c
use strict;
use warnings;
use FindBin;
use lib "$FindBin::Bin/../lib";
use i3test i3_autostart => 0;
use ExtraTestHelpers;

# Part A: lone pixel-bordered child in tabbed container
{
    my $cfg = <<'EOT';
font -misc-fixed-medium-r-normal--13-120-75-75-C-70-iso10646-1
default_border pixel 2
EOT
    my $pid = launch_with_config($cfg);

    my $ws = fresh_workspace;
    cmd 'layout tabbed';
    my $a = open_window(name => 'LT55');
    sync_with_i3;
    my $c = find_win_con('LT55');
    my $dh = $c->{deco_rect}->{height} // 0;
    diag("[#55a] lone child in tabbed: deco_height=$dh");
    cmp_ok($dh, '<', 5, '[#55a] i3 hides titlebar on sole pixel-bordered child in tabbed container (deco_height < 5 vs Sway ~25)');

    exit_gracefully($pid);
}

# Part B: smart_borders on overwritten by hide_edge_borders none in i3
{
    my $cfg = <<'EOT';
font -misc-fixed-medium-r-normal--13-120-75-75-C-70-iso10646-1
default_border pixel 4
gaps outer 20
smart_borders on
hide_edge_borders none
EOT
    my $pid = launch_with_config($cfg);

    my $ws = fresh_workspace;
    my $a = open_window(name => 'SB55');
    sync_with_i3;
    my $c = find_win_con('SB55');
    my $bw = $c->{rect}->{width} - $c->{window_rect}->{width};
    diag("[#55b] 1 window after smart_borders on + hide_edge_borders none: border_diff=$bw");
    is($bw, 8, '[#55b] i3 overwrote smart_borders on with hide_edge_borders none so 4px border stays visible');

    exit_gracefully($pid);
}

done_testing;
