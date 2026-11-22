#!perl
# Divergence #24: split v on focused workspace with 1 child wraps & steals focus in Sway
# i3: src/tree.c:340-349 | Sway: sway/tree/workspace.c:1054-1073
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
    cmd 'focus parent';
    cmd 'split v';
    my $shape = ws_shape($ws, mark_focus => 1);
    my $f = focused_node_info();
    diag("[#24] after split v on focused ws with 1 child: shape=$shape focused_type=$f->{type}");
    is($f->{type}, 'workspace', '[#24] focus remains on workspace');
    is($shape, 'V[A]', '[#24] ws layout changes directly without extra wrapper V[H[A]]');

    exit_gracefully($pid);
}

done_testing;
