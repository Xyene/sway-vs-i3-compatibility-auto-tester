#!perl
# Divergence #62a: focus_follows_mouse always intra-window motion refocuses hovered view in Sway vs treated as no in i3
# i3: src/config_directives.c (boolstr) | Sway: sway/input/seatop_default.c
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
focus_follows_mouse always
EOT
    my $pid = launch_with_config($cfg);

    my $ws = fresh_workspace;
    my $a = open_window(name => 'FFMA');
    my $b = open_window(name => 'FFMB');
    sync_with_i3;
    my $br = find_win_con('FFMB')->{rect};
    my ($bx, $by) = ($br->{x} + int($br->{width}/2), $br->{y} + int($br->{height}/2));
    $x->warp_pointer(0, $x->get_root_window(), 0, 0, 0, 0, $bx, $by);
    $x->get_input_focus_reply($x->get_input_focus()->{sequence});
    xtest_sync_with_i3;
    cmd '[title="^FFMA$"] focus';
    sync_with_i3;
    $x->warp_pointer(0, $x->get_root_window(), 0, 0, 0, 0, $bx + 25, $by + 10);
    $x->get_input_focus_reply($x->get_input_focus()->{sequence});
    xtest_sync_with_i3;
    my $f = focused_node_info();
    diag("[#62a] focus_follows_mouse always + intra-window motion inside FFMB after IPC focus FFMA: focused=$f->{name}");
    is($f->{name}, 'FFMA', '[#62a] i3 treats focus_follows_mouse always as no (keeps FFMA focused); Sway refocuses FFMB');

    exit_gracefully($pid);
}

done_testing;
