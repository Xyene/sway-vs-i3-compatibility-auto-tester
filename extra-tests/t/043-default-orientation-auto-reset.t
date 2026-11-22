#!perl
# Divergence #43: default_orientation auto after default_orientation vertical is a no-op in Sway
# i3: src/config_directives.c | Sway: sway/commands/default_orientation.c
use strict;
use warnings;
use FindBin;
use lib "$FindBin::Bin/../lib";
use i3test i3_autostart => 0;
use ExtraTestHelpers;

{
    my $cfg = <<'EOT';
font -misc-fixed-medium-r-normal--13-120-75-75-C-70-iso10646-1
default_orientation vertical
default_orientation auto
EOT
    my $pid = launch_with_config($cfg);

    my $ws = fresh_workspace;
    my $a = open_window(name => 'O1');
    my $b = open_window(name => 'O2');
    my $l = get_ws($ws)->{layout};
    diag("[#43] ws layout after default_orientation vertical then auto on 1280x800: $l");
    is($l, 'splith', '[#43] i3 resets default_orientation to auto (picks splith on wide 1280x800 output)');

    exit_gracefully($pid);
}

done_testing;
