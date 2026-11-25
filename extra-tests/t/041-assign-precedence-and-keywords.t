#!perl
# Divergence #41b/c: assign workspace-vs-output precedence and workspace keyword names (next)
# i3: src/manage.c, workspace_get | Sway: sway/tree/view.c (select_workspace)
use strict;
use warnings;
use FindBin;
use lib "$FindBin::Bin/../lib";
use i3test i3_autostart => 0;
use ExtraTestHelpers;

{
    my $cfg = <<'EOT';
font -misc-fixed-medium-r-normal--13-120-75-75-C-70-iso10646-1
fake-outputs 640x800+0+0,640x800+640+0
assign [title="^BOTH41$"] workspace ws_on_0
assign [title="^BOTH41$"] output fake-1
assign [title="^NEXTKW$"] next
EOT
    my $pid = launch_with_config($cfg);

    my $ws1 = fresh_workspace(output => 0);
    cmd 'workspace ws_on_0';
    my $dummy0 = open_window(name => 'DUM0');
    cmd "workspace $ws1";
    my $both = open_window(name => 'BOTH41', dont_map => 1);
    $both->map;
    sync_with_i3;
    my $omap = ws_output_map();
    my $ws_of_both;
    for my $k (keys %$omap) {
        $ws_of_both = $k if $k && get_ws($k) && find_win_con('BOTH41', get_ws($k));
    }
    my $out_of_both = $ws_of_both ? $omap->{$ws_of_both} : 'undef';
    diag("[#41b] BOTH41 placed on ws=$ws_of_both output=$out_of_both");
    is($out_of_both, 'fake-1', '[#41b] i3 applies output assignment even after earlier workspace assignment');

    cmd "workspace $ws1";
    my $nkw = open_window(name => 'NEXTKW', dont_map => 1);
    $nkw->map;
    sync_with_i3;
    my @names = @{get_workspace_names()};
    diag("[#41c] workspace names after assign NEXTKW to next: @names");
    ok(scalar(grep { $_ eq 'next' } @names), '[#41c] i3 creates literal workspace named "next"');

    exit_gracefully($pid);
}

done_testing;
