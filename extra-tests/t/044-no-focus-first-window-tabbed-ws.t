#!perl
# Divergence #44: no_focus suppresses focus on very first window of workspace_layout tabbed workspace in Sway
# i3: src/manage.c | Sway: sway/tree/view.c (should_focus)
use strict;
use warnings;
use FindBin;
use lib "$FindBin::Bin/../lib";
use i3test i3_autostart => 0;
use ExtraTestHelpers;

{
    my $cfg = <<'EOT';
font -misc-fixed-medium-r-normal--13-120-75-75-C-70-iso10646-1
workspace_layout tabbed
no_focus [title="^NF1$"]
EOT
    my $pid = launch_with_config($cfg);

    my $ws = fresh_workspace;
    my $nf = open_window(name => 'NF1');
    my $f = focused_node_info();
    diag("[#44] first window NF1 on tabbed workspace: focused=" . ($f->{name}//'undef') . " type=$f->{type}");
    is($f->{name}, 'NF1', '[#44] i3 ignores no_focus on sole window of workspace');

    exit_gracefully($pid);
}

done_testing;
