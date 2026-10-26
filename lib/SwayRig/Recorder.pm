package SwayRig::Recorder;

use strict;
use warnings;
use v5.10;

use POSIX qw(:sys_wait_h);
use Time::HiRes qw(sleep clock_gettime CLOCK_MONOTONIC);
use X11::XCB::Connection;

my $wf_recorder_pid;
my $ipc_skip_predicate;
my ($cached_keymap, $cached_keymap_display);
my %held_mods;

my %KEYSYM_NAMES = (
    0xff08 => 'BackSpace',
    0xff09 => 'Tab',
    0xff0d => 'Return',
    0xff13 => 'Pause',
    0xff14 => 'Scroll_Lock',
    0xff1b => 'Escape',
    0xff50 => 'Home',
    0xff51 => 'Left',
    0xff52 => 'Up',
    0xff53 => 'Right',
    0xff54 => 'Down',
    0xff55 => 'Page_Up',
    0xff56 => 'Page_Down',
    0xff57 => 'End',
    0xff61 => 'Print',
    0xff63 => 'Insert',
    0xff7f => 'Num_Lock',
    0xff8d => 'KP_Enter',
    0xffbe => 'F1',
    0xffbf => 'F2',
    0xffc0 => 'F3',
    0xffc1 => 'F4',
    0xffc2 => 'F5',
    0xffc3 => 'F6',
    0xffc4 => 'F7',
    0xffc5 => 'F8',
    0xffc6 => 'F9',
    0xffc7 => 'F10',
    0xffc8 => 'F11',
    0xffc9 => 'F12',
    0xffff => 'Delete',
    0x0020 => 'Space',
);

my %MOD_KEYSYMS = (
    0xffe1 => 'Shift',
    0xffe2 => 'Shift',
    0xffe3 => 'Ctrl',
    0xffe4 => 'Ctrl',
    0xffe7 => 'Alt',
    0xffe8 => 'Alt',
    0xffe9 => 'Alt',
    0xffea => 'Alt',
    0xffeb => 'Mod4',
    0xffec => 'Mod4',
);

my %BUTTON_NAMES = (
    1 => 'Left Click',
    2 => 'Middle Click',
    3 => 'Right Click',
    4 => 'Scroll Up',
    5 => 'Scroll Down',
    6 => 'Scroll Left',
    7 => 'Scroll Right',
    8 => 'Back Click',
    9 => 'Forward Click',
);

sub set_ipc_skip_predicate {
    my ($cb) = @_;
    $ipc_skip_predicate = $cb;
}

sub reset_held_mods {
    %held_mods = ();
}

sub stop_wf_recorder {
    return unless defined $wf_recorder_pid;
    my $pid = $wf_recorder_pid;
    undef $wf_recorder_pid;
    local $SIG{CHLD};
    sleep(0.25);
    kill('INT', $pid);
    for (1 .. 50) {
        my $res = waitpid($pid, WNOHANG);
        return if $res == $pid || $res == -1;
        sleep(0.05);
    }
    kill('TERM', $pid);
    sleep(0.2);
    if (waitpid($pid, WNOHANG) == 0) {
        kill('KILL', $pid);
        waitpid($pid, 0);
    }
}

sub start_wf_recorder {
    return unless $ENV{SWAY_RECORD} && $ENV{SWAY_RECORD_RAW};
    if (defined($ENV{SWAY_EVENT_LOG}) && length($ENV{SWAY_EVENT_LOG})) {
        if (open my $efh, '>', $ENV{SWAY_EVENT_LOG}) {
            close $efh;
        }
    }
    my $rec_pid = fork();
    if (defined($rec_pid) && $rec_pid == 0) {
        open(STDIN, '<', '/dev/null');
        open(STDOUT, '>', '/dev/null');
        open(STDERR, '>&STDOUT');
        exec(
            'wf-recorder',
            '-y', '-D', '--no-dmabuf',
            '-o', 'HEADLESS-1',
            '-c', 'libx264',
            '-p', 'preset=ultrafast',
            '-p', 'crf=23',
            '-x', 'yuv420p',
            '-r', '30',
            '-f', $ENV{SWAY_RECORD_RAW}
        ) or POSIX::_exit(127);
    }
    $wf_recorder_pid = $rec_pid if defined $rec_pid;
    $ENV{SWAY_RECORD_START} = clock_gettime(CLOCK_MONOTONIC);
    if (defined($rec_pid) && defined($ENV{SWAY_RECORD_PID_FILE}) && length($ENV{SWAY_RECORD_PID_FILE})) {
        if (open my $pf, '>', $ENV{SWAY_RECORD_PID_FILE}) {
            print $pf "$rec_pid\n";
            close $pf;
        }
    }
    if (defined($ENV{SWAY_RECORD_START_FILE}) && length($ENV{SWAY_RECORD_START_FILE})) {
        if (open my $sf, '>', $ENV{SWAY_RECORD_START_FILE}) {
            printf $sf "%.6f\n", $ENV{SWAY_RECORD_START};
            close $sf;
        }
    }
    sleep(0.15);
}

sub record_ipc_cmd {
    my ($cmd_str) = @_;
    return if $ipc_skip_predicate && $ipc_skip_predicate->();
    return unless $ENV{SWAY_RECORD} && ($ENV{SWAY_RECORD_CMDS} // 1);
    return unless defined($cmd_str);
    my $label = $cmd_str;
    $label =~ s/\s+/ /g;
    $label =~ s/^\s+|\s+$//g;
    return unless length($label);
    return if $label =~ m{^(?:workspace\s+/tmp/|nop\b|exit\b)};
    if (length($label) > 56) {
        $label = substr($label, 0, 53) . '...';
    }
    my $delay = $ENV{SWAY_RECORD_CMD_DELAY} // 0.35;
    my $dur = ($delay > 0.05) ? ($delay - 0.03) : 0.30;
    if (defined($ENV{SWAY_EVENT_LOG}) && length($ENV{SWAY_EVENT_LOG})) {
        my $start = $ENV{SWAY_RECORD_START} // $^T;
        my $elapsed = clock_gettime(CLOCK_MONOTONIC) - $start;
        $elapsed = 0 if $elapsed < 0;
        if (open my $fh, '>>', $ENV{SWAY_EVENT_LOG}) {
            printf $fh "%.3f\t%s\t%.2f\n", $elapsed, $label, $dur;
            close $fh;
        }
    }
    sleep($delay) if $delay > 0;
}

sub _resolve_keysym {
    my ($keycode) = @_;
    my $disp = $ENV{DISPLAY} // '';
    if (!defined($cached_keymap) || ($cached_keymap_display // '') ne $disp) {
        no warnings 'once';
        my $conn = $i3test::x;
        if (!$conn && length($disp)) {
            $conn = eval { X11::XCB::Connection->new };
        }
        if ($conn) {
            $cached_keymap = eval { $conn->get_keymap };
            $cached_keymap_display = $disp;
        }
    }
    return 0 unless $cached_keymap && $keycode >= 0 && $keycode < @$cached_keymap;
    my $entry = $cached_keymap->[$keycode];
    return 0 unless $entry && ref($entry) eq 'ARRAY';
    return $entry->[0] // 0;
}

sub record_event {
    my ($label) = @_;
    return unless $ENV{SWAY_RECORD};
    if (defined($ENV{SWAY_EVENT_LOG}) && length($ENV{SWAY_EVENT_LOG})) {
        my $start = $ENV{SWAY_RECORD_START} // $^T;
        my $elapsed = clock_gettime(CLOCK_MONOTONIC) - $start;
        $elapsed = 0 if $elapsed < 0;
        if (open my $fh, '>>', $ENV{SWAY_EVENT_LOG}) {
            printf $fh "%.3f\t%s\n", $elapsed, $label;
            close $fh;
        }
    }
}

sub record_key {
    my ($keycode, $is_press) = @_;
    return unless $ENV{SWAY_RECORD};
    my $ks = _resolve_keysym($keycode);
    if (exists $MOD_KEYSYMS{$ks}) {
        my $mod = $MOD_KEYSYMS{$ks};
        if ($is_press) {
            $held_mods{$mod} = 1;
        } else {
            delete $held_mods{$mod};
        }
        return;
    }
    return unless $is_press;

    my $name;
    if (exists $KEYSYM_NAMES{$ks}) {
        $name = $KEYSYM_NAMES{$ks};
    } elsif ($ks >= 0x21 && $ks <= 0x7e) {
        $name = chr($ks);
    } else {
        $name = "Key_$keycode";
    }
    my @mods = grep { $held_mods{$_} } qw(Mod4 Ctrl Alt Shift);
    my $label = join('+', @mods, $name);
    record_event($label);
    sleep(0.5);
}

sub record_button {
    my ($button, $is_press) = @_;
    return unless $ENV{SWAY_RECORD} && $is_press;
    my $name = $BUTTON_NAMES{$button} // "Button $button";
    my @mods = grep { $held_mods{$_} } qw(Mod4 Ctrl Alt Shift);
    my $label = @mods ? join('+', @mods, $name) : $name;
    record_event($label);
    sleep(1.0);
}

1;
