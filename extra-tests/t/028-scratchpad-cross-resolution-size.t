#!perl
# Divergence #28: Scratchpad initial sizing uses target output on show in i3 vs source output on hide in Sway
# i3: src/scratchpad.c:63-72, 192-199 | Sway: sway/tree/root.c:115-119, sway/tree/container.c:915-936
use strict;
use warnings;
use FindBin;
use lib "$FindBin::Bin/../lib";
use i3test i3_autostart => 0;
use ExtraTestHelpers;

{
    my $cfg = <<'EOT';
font -misc-fixed-medium-r-normal--13-120-75-75-C-70-iso10646-1
fake-outputs 800x600+0+0,1200x900+800+0
EOT
    my $pid = launch_with_config($cfg);

    my $ws1 = fresh_workspace_on('fake-0');
    my $w = open_window(name => 'SP28');
    cmd 'move scratchpad';
    my $ws2 = fresh_workspace_on('fake-1');
    cmd '[title="^SP28$"] scratchpad show';
    sync_with_i3;
    my $fc = get_ws($ws2)->{floating_nodes}->[0];
    my $r = $fc->{rect};
    diag("[#28] SP28 floating rect on 1200x900 output: $r->{width}x$r->{height}+$r->{x}+$r->{y}");
    cmp_ok($r->{width}, '>=', 550, '[#28] i3 sizes fresh scratchpad window to ~50% (600px) of target 1200x900 output');

    exit_gracefully($pid);
}

done_testing;
