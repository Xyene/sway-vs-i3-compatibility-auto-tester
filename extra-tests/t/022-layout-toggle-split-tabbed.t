#!perl
# Divergence #22: layout toggle split tabbed from splith goes to splitv in i3 vs tabbed in Sway
# i3: src/con.c:2137-2174 | Sway: sway/commands/layout.c:72-93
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
    my $x = open_window(name => 'X22');
    my $a = open_window(name => 'A22');
    cmd 'split h';
    my $b = open_window(name => 'B22');
    cmd 'layout toggle split tabbed';
    my $p = find_con(get_ws($ws), sub { grep { ($_->{name}//'') eq 'B22' } @{$_[0]->{nodes}//[]} });
    my $l = $p->{layout};
    diag("[#22] layout after 'layout toggle split tabbed' from splith: $l (shape=" . ws_shape($ws) . ")");
    is($l, 'splitv', '[#22] i3 treats split as splitv and switches splith -> splitv instead of tabbed');

    exit_gracefully($pid);
}

done_testing;
