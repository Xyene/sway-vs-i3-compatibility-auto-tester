package i3test::XTEST;
# Wayland virtual-keyboard / virtual-pointer shim replacing Inline::C XTEST.

use strict;
use warnings;
use v5.10;

use IPC::Open2 qw(open2);
use IO::Handle;
use List::Util qw(max);
use POSIX qw(:sys_wait_h);
use Time::HiRes qw(sleep);
use Test::More ();
use AnyEvent::I3;
use X11::XCB qw(:all);
use X11::XCB::Connection;
require SwayRig::Recorder;

use Exporter ();
our @EXPORT = qw(
    inlinec_connect
    xtest_sync_with
    xtest_sync_with_i3
    set_xkb_group
    xtest_key_press
    xtest_key_release
    xtest_button_press
    xtest_button_release
    xtest_motion_notify
    invalidate_layout_cache
    binding_events
);

my ($shim_out, $shim_in, $shim_pid, $shim_wayland_display);
my ($cached_lw, $cached_lh);
my ($last_pointer_x, $last_pointer_y) = (0, 0);
my ($on_key_hook, $on_button_hook, $on_shutdown_hook);

sub register_input_hooks {
    my (%hooks) = @_;
    $on_key_hook      = $hooks{on_key}      if exists $hooks{on_key};
    $on_button_hook   = $hooks{on_button}   if exists $hooks{on_button};
    $on_shutdown_hook = $hooks{on_shutdown} if exists $hooks{on_shutdown};
}

sub shutdown_shim {
    if (defined $shim_in) {
        eval { close $shim_in; };
        undef $shim_in;
    }
    if (defined $shim_out) {
        eval { close $shim_out; };
        undef $shim_out;
    }
    if (defined $shim_pid) {
        my $pid = $shim_pid;
        undef $shim_pid;
        for (1 .. 20) {
            last if waitpid($pid, WNOHANG) != 0;
            sleep(0.02);
        }
        if (waitpid($pid, WNOHANG) == 0) {
            kill('TERM', $pid);
            sleep(0.05);
            if (waitpid($pid, WNOHANG) == 0) {
                kill('KILL', $pid);
                waitpid($pid, 0);
            }
        }
    }
    undef $shim_wayland_display;
    $on_shutdown_hook->() if $on_shutdown_hook;
}

sub _ensure_shim {
    my $wd = $ENV{WAYLAND_DISPLAY} // '';
    if (defined($shim_pid) && defined($shim_wayland_display) && $shim_wayland_display eq $wd) {
        if (waitpid($shim_pid, WNOHANG) == 0) {
            return 1;
        }
        undef $shim_pid;
    }

    if (defined $shim_pid) {
        shutdown_shim();
        invalidate_layout_cache();
    }

    my $bin = $ENV{SWAY_XTEST_SHIM} // '/rig/bin/sway-xtest-shim';
    die "sway-xtest-shim not found or not executable: $bin" unless -x $bin;

    local $SIG{PIPE} = 'IGNORE';
    $shim_pid = open2($shim_out, $shim_in, $bin);
    $shim_in->autoflush(1);
    $shim_wayland_display = $wd;
    return 1;
}

sub _send_cmd {
    my ($line) = @_;
    _ensure_shim();
    local $SIG{PIPE} = 'IGNORE';
    print $shim_in "$line\n" or die "Failed to write to sway-xtest-shim: $!";
    my $resp = <$shim_out>;
    die "EOF from sway-xtest-shim on '$line'" unless defined $resp;
    chomp $resp;
    return ($resp eq 'OK') ? 1 : 0;
}

sub invalidate_layout_cache {
    undef $cached_lw;
    undef $cached_lh;
}

sub _layout_bounds {
    return ($cached_lw, $cached_lh) if defined($cached_lw) && defined($cached_lh);

    my ($max_x, $max_y) = (0, 0);
    my $sock = defined(&i3test::get_socket_path) ? i3test::get_socket_path() : ($ENV{SWAYSOCK} // $ENV{I3SOCK});
    if (defined($sock) && -S $sock) {
        my $outputs = eval { AnyEvent::I3::i3($sock)->get_outputs->recv };
        if ($outputs && ref($outputs) eq 'ARRAY') {
            for my $out (@$outputs) {
                next unless $out->{active};
                my $r = $out->{rect} or next;
                $max_x = max($max_x, ($r->{x} // 0) + ($r->{width}  // 0));
                $max_y = max($max_y, ($r->{y} // 0) + ($r->{height} // 0));
            }
        }
    }
    $cached_lw = $max_x > 0 ? $max_x : 1280;
    $cached_lh = $max_y > 0 ? $max_y : 720;
    return ($cached_lw, $cached_lh);
}

sub inlinec_connect {
    if (defined($ENV{WAYLAND_DISPLAY}) && length($ENV{WAYLAND_DISPLAY})) {
        return _ensure_shim();
    }
    return 1;
}

sub xtest_key_press {
    my ($detail) = @_;
    my $evdev = int($detail) - 8;
    return 0 if $evdev < 0;
    my $ok = _send_cmd("KEY $evdev 1");
    $on_key_hook->($detail, 1) if $on_key_hook;
    return $ok;
}

sub xtest_key_release {
    my ($detail) = @_;
    my $evdev = int($detail) - 8;
    return 0 if $evdev < 0;
    my $ok = _send_cmd("KEY $evdev 0");
    $on_key_hook->($detail, 0) if $on_key_hook;
    return $ok;
}

sub xtest_motion_notify {
    my ($x, $y) = @_;
    my ($lw, $lh) = _layout_bounds();
    my $ix = int($x // 0);
    my $iy = int($y // 0);
    ($last_pointer_x, $last_pointer_y) = ($ix, $iy);
    return _send_cmd("MOTION $ix $iy $lw $lh");
}

sub xtest_button_press {
    my ($button, $x, $y) = @_;
    if (defined($x) && defined($y)) {
        xtest_motion_notify($x, $y);
    }
    my $ok = _send_cmd("BUTTON " . int($button) . " 1");
    $on_button_hook->($button, 1) if $on_button_hook;
    return $ok;
}

sub xtest_button_release {
    my ($button, $x, $y) = @_;
    if (defined($x) && defined($y)) {
        my ($tx, $ty) = (int($x), int($y));
        if ($tx != $last_pointer_x || $ty != $last_pointer_y) {
            my ($sx, $sy) = ($last_pointer_x, $last_pointer_y);
            for my $step (1 .. 5) {
                my $mx = int($sx + ($tx - $sx) * $step / 5);
                my $my = int($sy + ($ty - $sy) * $step / 5);
                xtest_motion_notify($mx, $my);
                _send_cmd('SYNC');
            }
        } else {
            xtest_motion_notify($tx, $ty);
        }
    }
    my $ok = _send_cmd("BUTTON " . int($button) . " 0");
    $on_button_hook->($button, 0) if $on_button_hook;
    return $ok;
}

sub set_xkb_group {
    my ($group) = @_;
    return _send_cmd("MOD 0 0 0 " . int($group // 0));
}

sub xtest_sync_with_i3 {
    _send_cmd('SYNC');
    if (defined(&i3test::sync_with_i3)) {
        i3test::sync_with_i3();
    }
    return 1;
}

sub xtest_sync_with {
    return xtest_sync_with_i3();
}

{
    no warnings qw(redefine once);
    *X11::XCB::Connection::test_fake_input = sub {
        my $self = shift;
        my ($type, $detail, @rest) = @_;
        my ($rx, $ry);
        if (@rest >= 4) {
            ($rx, $ry) = ($rest[2], $rest[3]);
        } elsif (@rest == 2) {
            ($rx, $ry) = @rest;
        }

        my $is_num = (defined($type) && $type =~ /^\d+$/);
        if ((!$is_num && $type eq 'KeyPress') || ($is_num && $type == KEY_PRESS)) {
            return xtest_key_press($detail);
        } elsif ((!$is_num && $type eq 'KeyRelease') || ($is_num && $type == KEY_RELEASE)) {
            return xtest_key_release($detail);
        } elsif ((!$is_num && $type eq 'ButtonPress') || ($is_num && $type == BUTTON_PRESS)) {
            return xtest_button_press($detail, $rx, $ry);
        } elsif ((!$is_num && $type eq 'ButtonRelease') || ($is_num && $type == BUTTON_RELEASE)) {
            return xtest_button_release($detail, $rx, $ry);
        } elsif ((!$is_num && $type eq 'MotionNotify') || ($is_num && $type == MOTION_NOTIFY)) {
            return xtest_motion_notify($rx, $ry);
        }
        return 0;
    };
}

register_input_hooks(
    on_key      => \&SwayRig::Recorder::record_key,
    on_button   => \&SwayRig::Recorder::record_button,
    on_shutdown => \&SwayRig::Recorder::reset_held_mods,
);

sub import {
    my ($class, %args) = @_;
    Test::More::ok(inlinec_connect(), 'Connect to sway-xtest-shim');
    goto \&Exporter::import;
}

END {
    local $?;
    shutdown_shim();
}

1;
