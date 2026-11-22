#!perl
# Divergence #32: resize on child inside floating split container resizes outer floating con in i3 vs inner child in Sway
# i3: src/commands.c:569, 643 | Sway: sway/commands/resize.c:455, 519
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
    my $anc = open_window(name => 'ANC32');
    my $a = open_window(name => 'FA32');
    cmd 'split v';
    my $b = open_window(name => 'FB32');
    cmd 'layout splith';
    cmd 'focus parent';
    cmd 'floating enable';
    cmd 'resize set 400 px 300 px';
    unmap_and_wait($anc);
    cmd '[title="^FA32$"] focus';
    sync_with_i3;
    my $outer_before = get_ws($ws)->{floating_nodes}->[0]->{rect}->{width};
    my $a_before = find_win_con('FA32')->{rect}->{width};
    cmd 'resize grow width 60 px';
    sync_with_i3;
    my $outer_after = get_ws($ws)->{floating_nodes}->[0]->{rect}->{width};
    my $a_after = find_win_con('FA32')->{rect}->{width};
    diag("[#32] outer width $outer_before -> $outer_after; FA width $a_before -> $a_after");
    is($outer_after, $outer_before + 60, '[#32] i3 resizes outer floating container when resize is run on child FA32');

    exit_gracefully($pid);
}

done_testing;
