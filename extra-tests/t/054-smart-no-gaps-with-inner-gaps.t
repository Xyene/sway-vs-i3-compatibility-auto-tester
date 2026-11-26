#!perl
# Divergence #54: hide_edge_borders smart_no_gaps with gaps inner > 0 and gaps outer 0
# i3: src/con.c (has_outer_gaps) | Sway: sway/tree/workspace.c:1024-1027
use strict;
use warnings;
use FindBin;
use lib "$FindBin::Bin/../lib";
use i3test i3_autostart => 0;
use ExtraTestHelpers;

{
    my $cfg = <<'EOT';
font -misc-fixed-medium-r-normal--13-120-75-75-C-70-iso10646-1
default_border pixel 4
gaps inner 15
gaps outer 0
hide_edge_borders smart_no_gaps
EOT
    my $pid = launch_with_config($cfg);

    my $ws = fresh_workspace;
    my $a = open_window(name => 'G54');
    sync_with_i3;
    my $c = find_win_con('G54');
    my $bw = $c->{rect}->{width} - $c->{window_rect}->{width};
    diag("[#54] G54 rect=$c->{rect}->{width} win_rect=$c->{window_rect}->{width} border_diff=$bw");
    is($bw, 0, '[#54] i3 hides borders under smart_no_gaps when only gaps inner > 0');

    exit_gracefully($pid);
}

done_testing;
