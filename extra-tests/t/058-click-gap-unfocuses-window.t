#!perl
# Divergence #58: Clicking a gap / empty space on the current workspace unfocuses active window to workspace in Sway
# i3: src/click.c:407-420 | Sway: sway/input/seatop_default.c:377-384
use strict;
use warnings;
use FindBin;
use lib "$FindBin::Bin/../lib";
use i3test i3_autostart => 0;
use i3test::XTEST;
use ExtraTestHelpers;

{
    my $cfg = <<'EOT';
font -misc-fixed-medium-r-normal--13-120-75-75-C-70-iso10646-1
focus_follows_mouse no
default_border normal
gaps inner 40
gaps outer 40
EOT
    my $pid = launch_with_config($cfg);

    my $ws = fresh_workspace;
    my $a = open_window(name => 'GAP58');
    sync_with_i3;
    my $gr = find_win_con('GAP58')->{rect};
    diag("[#58] GAP58 rect=$gr->{width}x$gr->{height}+$gr->{x}+$gr->{y}");
    xtest_button_press(1, 10, 10);
    xtest_button_release(1, 10, 10);
    xtest_sync_with_i3;
    my $f = focused_node_info();
    my $ws_focused = get_ws($ws)->{focused} // 0;
    diag("[#58] after clicking gap (10,10) on current ws: focused_type=$f->{type} name=" . ($f->{name}//'undef') . " ws_focused=$ws_focused");
    is($f->{type}, 'con', '[#58] window stays focused when clicking gap on current workspace');

    exit_gracefully($pid);
}

done_testing;
