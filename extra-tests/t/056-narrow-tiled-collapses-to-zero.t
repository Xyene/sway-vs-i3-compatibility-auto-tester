#!perl
# Divergence #56: Narrow/short tiled containers (<10px) collapse to 0x0 in Sway
# i3: src/render.c | Sway: sway/tree/arrange.c:91-94, 175-178
use strict;
use warnings;
use FindBin;
use lib "$FindBin::Bin/../lib";
use i3test i3_autostart => 0;
use ExtraTestHelpers;

{
    my $cfg = <<'EOT';
font -misc-fixed-medium-r-normal--13-120-75-75-C-70-iso10646-1
fake-outputs 100x100+0+0
EOT
    my $pid = launch_with_config($cfg);

    my $ws = fresh_workspace(output => 0);
    my @wins = map { open_window(name => "N$_") } (1 .. 12);
    sync_with_i3;
    my @widths = map { find_win_con("N$_")->{rect}->{width} } (1 .. 12);
    diag("[#56] 12 tiled windows on 100px output widths: @widths");
    my $zeros = grep { $_ == 0 } @widths;
    is($zeros, 0, '[#56] i3 keeps non-zero width even below 10px (Sway collapses to 0x0)');

    exit_gracefully($pid);
}

done_testing;
