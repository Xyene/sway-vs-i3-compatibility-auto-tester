#!perl
# Divergence #2: Redundant H/V container squashing reverses child order and skips floating subtrees
# i3: src/tree.c:657-746 | Sway: sway/tree/container.c:1758-1770, sway/tree/workspace.c:1118-1123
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

    # Tiled redundant split flattening: H[ V[ H[A, B, C], Y ], D ] + move Y right
    my $ws = fresh_workspace;
    my $a = open_window(name => 'A');
    my $d = open_window(name => 'D');
    cmd '[title="^A$"] focus';
    cmd 'split v';
    my $y = open_window(name => 'Y');
    cmd '[title="^A$"] focus';
    cmd 'split h';
    my $b = open_window(name => 'B');
    my $c = open_window(name => 'C');
    diag("[#2a] before Y move right: " . ws_shape($ws));
    cmd '[title="^Y$"] focus';
    cmd 'move right';
    diag("[#2a] after Y move right:  " . ws_shape($ws));
    my $ws_con = get_ws($ws);
    my @leaves = map { $_->{name} } find_all_cons($ws_con, sub { $_[0]->{name} && $_[0]->{name} =~ /^[ABCDY]$/ });
    is_deeply(\@leaves, [ 'A', 'B', 'C', 'Y', 'D' ], '[#2a] squashed children keep forward order A, B, C (not reversed C, B, A)');

    # Floating nested redundant split flattening: F[ H[ V[ H[FA, FD, FE], FC ], FB ] ] + move FC right
    my $ws2 = fresh_workspace;
    my $anc2 = open_window(name => 'ANC2');
    my $fa = open_window(name => 'FA');
    cmd 'split v';
    my $fb = open_window(name => 'FB');
    cmd 'layout splith';
    cmd 'focus parent';
    cmd 'floating enable';
    unmap_and_wait($anc2);
    cmd '[title="^FA$"] focus';
    cmd 'split v';
    my $fc = open_window(name => 'FC');
    cmd '[title="^FA$"] focus';
    cmd 'split h';
    my $fd = open_window(name => 'FD');
    my $fe = open_window(name => 'FE');
    cmd '[title="^FC$"] focus';
    cmd 'move right';
    my $fshape = ws_shape($ws2, with_floating => 1);
    diag("[#2b] floating shape after FC move right: $fshape");
    my $fl = get_ws($ws2)->{floating_nodes}->[0];
    my @f_names = map { $_->{name} } find_all_cons($fl, sub { $_[0]->{name} && $_[0]->{name} =~ /^F[ABCDE]$/ });
    is_deeply(\@f_names, [ 'FA', 'FD', 'FE', 'FC', 'FB' ], '[#2b] floating children keep forward order FA, FD, FE, FC, FB');
    ok($fshape !~ /V\[/, '[#2b] redundant V inside floating split is flattened');

    exit_gracefully($pid);
}

done_testing;
