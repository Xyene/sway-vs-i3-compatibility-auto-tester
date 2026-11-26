#!perl
# Divergence #59: Mod+Right-Click tiling resize picks 1D nearest edge in i3 vs 2D corner in Sway
# i3: src/click.c (floating_mod_on_tiled_client) | Sway: sway/input/seatop_default.c:418-439
use strict;
use warnings;
use FindBin;
use lib "$FindBin::Bin/../lib";
use i3test i3_autostart => 0;
use i3test::XTEST;
use ExtraTestHelpers;

sub _drag_steps {
    my ($btn, $x0, $y0, $x1, $y1, $steps) = @_;
    $steps //= 6;
    $x->warp_pointer(0, $x->get_root_window(), 0, 0, 0, 0, $x0, $y0);
    $x->get_input_focus_reply($x->get_input_focus()->{sequence});
    xtest_button_press($btn, $x0, $y0);
    xtest_sync_with_i3;
    for my $i (1 .. $steps) {
        my $ix = int($x0 + ($x1 - $x0) * $i / $steps);
        my $iy = int($y0 + ($y1 - $y0) * $i / $steps);
        $x->warp_pointer(0, $x->get_root_window(), 0, 0, 0, 0, $ix, $iy);
        $x->get_input_focus_reply($x->get_input_focus()->{sequence});
        xtest_sync_with_i3;
    }
    xtest_button_release($btn, $x1, $y1);
    xtest_sync_with_i3;
}

{
    my $cfg = <<'EOT';
font -misc-fixed-medium-r-normal--13-120-75-75-C-70-iso10646-1
floating_modifier Mod1
focus_follows_mouse no
default_border normal
EOT
    my $pid = launch_with_config($cfg);

    my $ws = fresh_workspace;
    my $c = open_window(name => 'R59C');
    my $a = open_window(name => 'R59A');
    cmd 'split v';
    my $b = open_window(name => 'R59B');
    cmd '[title="^R59A$"] focus';
    sync_with_i3;
    my $ar = find_win_con('R59A')->{rect};
    my $cr_before = find_win_con('R59C')->{rect}->{width};
    my $sx = $ar->{x} + int($ar->{width} * 0.35);
    my $sy = $ar->{y} + $ar->{height} - 20;
    xtest_key_press(64); # Alt_L (Mod1)
    xtest_sync_with_i3;
    _drag_steps(3, $sx, $sy, $sx - 80, $sy + 80, 6);
    xtest_key_release(64);
    xtest_sync_with_i3;
    my $ar_after = find_win_con('R59A')->{rect};
    my $cr_after = find_win_con('R59C')->{rect}->{width};
    diag("[#59] start=($sx,$sy) R59A $ar->{width}x$ar->{height}->$ar_after->{width}x$ar_after->{height}; R59C width $cr_before->$cr_after");
    is($cr_after, $cr_before, '[#59] i3 only resizes 1D nearest edge (bottom), leaving sibling R59C width unchanged');
    cmp_ok($ar_after->{height}, '>', $ar->{height}, '[#59] bottom edge resized R59A height');

    exit_gracefully($pid);
}

done_testing;
