#!perl
# Divergence #26: Auto scratchpad show prefers visible scratchpad window on another workspace
# i3: src/scratchpad.c:133-152 | Sway: sway/commands/scratchpad.c:53-72 (pending.parent bug)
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

    my $ws1 = fresh_workspace;
    my ($ca, $a) = open_disposable_window(name => 'SPA');
    cmd 'move scratchpad';
    my ($cb, $b) = open_disposable_window(name => 'SPB');
    cmd 'move scratchpad';
    cmd '[title="^SPB$"] scratchpad show';
    my $ws2 = fresh_workspace;
    cmd 'scratchpad show';
    sync_with_i3;
    my $on_ws2 = [ map { $_->{name} } find_all_cons(get_ws($ws2), sub { $_[0]->{window} }) ];
    diag("[#26] ws2 windows after auto scratchpad show: @$on_ws2");
    is_deeply($on_ws2, [ 'SPB' ], '[#26] i3 pulls visible SPB from ws1 to ws2');
    $a->unmap; $b->unmap; $ca->flush; $cb->flush; sync_with_i3;

    exit_gracefully($pid);
}

done_testing;
