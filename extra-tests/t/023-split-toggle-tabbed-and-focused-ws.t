#!perl
# Divergence #23: split toggle inside tabbed/stacked or on focused splitv workspace
# i3: src/commands.c:1193-1205 | Sway: sway/commands/split.c:69-75, 107-113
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
    cmd 'layout tabbed';
    my $a = open_window(name => 'A');
    cmd 'split toggle';
    my $p = find_con(get_ws($ws), sub { grep { ($_->{name}//'') eq 'A' } @{$_[0]->{nodes}//[]} });
    my $new_parent_layout = $p->{layout};
    diag("[#23a] split toggle inside tabbed created: " . ($new_parent_layout // 'undef') . " shape=" . ws_shape($ws));
    is($new_parent_layout, 'splith', '[#23a] i3 split toggle inside tabbed picks splith');

    my $ws2 = fresh_workspace;
    cmd 'layout splitv';
    my $x = open_window(name => 'X');
    cmd 'focus parent';
    cmd 'split toggle';
    my $l2 = get_ws($ws2)->{layout};
    diag("[#23b] split toggle on focused splitv workspace: layout=$l2");
    is($l2, 'splith', '[#23b] i3 toggles focused splitv workspace to splith');

    exit_gracefully($pid);
}

done_testing;
