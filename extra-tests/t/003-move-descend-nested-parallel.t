#!perl
# Divergence #3: Moving into deeply nested parallel bordering branches stops at top parallel container in Sway
# i3: src/move.c:316-326, src/con.c:1744-1805 | Sway: sway/commands/move.c:149-159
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
    my $a = open_window(name => 'A');
    my $b = open_window(name => 'B');
    cmd 'split h';
    my $d = open_window(name => 'D');
    cmd '[title="^B$"] focus';
    cmd 'focus parent';
    cmd 'layout tabbed';
    cmd '[title="^B$"] focus';
    cmd 'split v';
    my $c = open_window(name => 'C');
    cmd '[title="^B$"] focus';
    cmd '[title="^A$"] focus';
    diag("[#3] before move right: " . ws_shape($ws, mark_focus => 1));
    cmd 'move right';
    diag("[#3] after move right:  " . ws_shape($ws, mark_focus => 1));
    my $v_con = find_con(get_ws($ws), sub { ($_[0]->{layout} // '') eq 'splitv' });
    my @v_leaves = map { $_->{name} } @{$v_con->{nodes} // []};
    is_deeply(\@v_leaves, [ 'B', 'A', 'C' ], '[#3] i3 descends through nested parallel H into V[B, A, C] rather than stopping at H');

    exit_gracefully($pid);
}

done_testing;
