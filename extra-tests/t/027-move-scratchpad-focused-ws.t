#!perl
# Divergence #27: move scratchpad when focused on a workspace moves all children (including floating) separately
# i3: src/scratchpad.c:20-31 | Sway: sway/commands/move.c:917-930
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
    my ($c1, $t1) = open_disposable_window(name => 'T27_1');
    my ($c2, $t2) = open_disposable_window(name => 'T27_2');
    my $f1 = open_floating_window(name => 'F27_1');
    cmd '[title="^T27_1$"] focus';
    cmd 'focus parent';
    my $res = cmd_result('move scratchpad');
    sync_with_i3;
    my $left_tiling = scalar(@{get_ws($ws)->{nodes} // []});
    my $left_float = scalar(@{get_ws($ws)->{floating_nodes} // []});
    my $sp = scratchpad_names();
    diag("[#27] success=$res->{success} left_tiling=$left_tiling left_float=$left_float scratchpad=@$sp");
    ok($res->{success}, '[#27] move scratchpad succeeded');
    is($left_float, 0, '[#27] i3 moved floating window to scratchpad too');
    my $tree = get_tree();
    my ($i3root) = grep { $_->{name} eq '__i3' } @{$tree->{nodes}};
    my $scratch = $i3root ? find_con($i3root, sub { ($_[0]->{name}//'') eq '__i3_scratch' }) : undef;
    is(scalar(@{($scratch ? $scratch->{floating_nodes} : []) // []}), 3, '[#27] i3 created 3 separate scratchpad items');
    $t1->unmap; $t2->unmap; $f1->unmap; $c1->flush; $c2->flush; wait_for_unmap($f1); sync_with_i3;

    exit_gracefully($pid);
}

done_testing;
