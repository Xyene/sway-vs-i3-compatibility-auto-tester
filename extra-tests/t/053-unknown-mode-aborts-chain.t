#!perl
# Divergence #53: mode with an unknown mode name returns CMD_INVALID and aborts ;-chain in Sway
# i3: src/bindings.c:639-676 | Sway: sway/commands/mode.c, sway/commands.c:304-307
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
    my $w = open_window(name => 'M53');
    my $reply = i3(get_socket_path())->command('mode nonexistent_mode_53; workspace after_mode_53')->recv;
    my $fws = focused_ws();
    diag("[#53] mode nonexistent; workspace after: reply0=$reply->[0]->{success} reply1=" . ($reply->[1] ? $reply->[1]->{success} : 'missing') . " fws=$fws");
    ok($reply->[0]->{success}, '[#53] i3 returns success:true on unknown mode');
    is($fws, 'after_mode_53', '[#53] subsequent ;-chained workspace command still executed');

    exit_gracefully($pid);
}

done_testing;
