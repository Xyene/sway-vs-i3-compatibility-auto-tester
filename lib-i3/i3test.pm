package i3test;
# Reference i3 harness wrapper for lockstep comparison inside Xvfb.

use strict;
use warnings;
use v5.10;

use File::Temp qw(tempfile tempdir);
use File::Basename qw(dirname);
use POSIX qw(:sys_wait_h);
use Time::HiRes qw(sleep clock_gettime CLOCK_MONOTONIC);

my $I3_LIB;
BEGIN {
    $I3_LIB = $ENV{I3_TEST_LIB} // q(/rig/build/i3-test-lib);
    if (!grep { $_ eq $I3_LIB } @INC) {
        push @INC, $I3_LIB;
    }
    my $common_lib = dirname(__FILE__) . '/../lib-common';
    push @INC, $common_lib if -d $common_lib && !grep { $_ eq $common_lib } @INC;
    push @INC, q(/rig/lib-common) unless grep { $_ eq q(/rig/lib-common) } @INC;
    require "$I3_LIB/i3test.pm";
}

require LockstepRecorder;

my $tester = Test::Builder->new();
my $ref_i3_pid;
my $ref_i3_autostart = 0;
my $ref_i3_sock;
my @ref_temp_dirs;

sub _prepare_i3_config {
    my ($raw_config, $sock_path) = @_;
    my @out_lines = ("ipc-socket $sock_path");
    my $replaced_font = 0;
    for my $line (split /\r?\n/, $raw_config) {
        next if $line =~ /^\s*ipc-socket\b/;
        if ($line =~ /^\s*font\s+-/) {
            push @out_lines, 'font pango:DejaVu Sans Mono 10';
            $replaced_font = 1;
            next;
        }
        push @out_lines, $line;
    }
    unless (grep { /^\s*font\b/ } @out_lines) {
        push @out_lines, 'font pango:DejaVu Sans Mono 10';
    }
    return join("\n", @out_lines) . "\n";
}

END {
    return if !defined($ref_i3_pid) && !$ref_i3_autostart;
    local $SIG{CHLD};
    local $?;
    if (defined($ref_i3_pid)) {
        i3test::exit_gracefully($ref_i3_pid);
    }
}

{
    no warnings qw(redefine once);

    my $orig_ae_new = \&AnyEvent::I3::new;
    *AnyEvent::I3::new = sub {
        my ($class, $path) = @_;
        if (!defined($path) && defined($ref_i3_sock) && length($ref_i3_sock)) {
            $path = $ref_i3_sock;
        }
        return $orig_ae_new->($class, $path);
    };

    *AnyEvent::I3::get_socket_path = sub {
        return $ref_i3_sock if defined($ref_i3_sock) && length($ref_i3_sock);
        return $ENV{I3SOCK} if defined($ENV{I3SOCK}) && length($ENV{I3SOCK});
        return undef;
    };

    my $orig_util_sock = \&i3test::Util::get_socket_path;
    *i3test::Util::get_socket_path = sub {
        return $ref_i3_sock if defined($ref_i3_sock) && length($ref_i3_sock);
        return $orig_util_sock->(@_);
    };

    *i3test::get_socket_path = sub {
        return $ref_i3_sock if defined($ref_i3_sock) && length($ref_i3_sock);
        return $ENV{I3SOCK} if defined($ENV{I3SOCK}) && length($ENV{I3SOCK});
        return undef;
    };

    *i3test::launch_with_config = sub {
        my ($config, %args) = @_;

        my $raw_config;
        if ($config ne '-default') {
            $raw_config = $config;
        } else {
            my $default_cfg = '/rig/vendor/i3/testcases/i3-test.config';
            open(my $conf_fh, '<', $default_cfg)
                or $tester->BAIL_OUT("could not open default config $default_cfg: $!");
            local $/;
            $raw_config = <$conf_fh>;
            close($conf_fh);
        }

        my @tmpdir_opt = (defined($ENV{SWAY_RIG_TMPDIR}) && -d $ENV{SWAY_RIG_TMPDIR})
            ? (DIR => $ENV{SWAY_RIG_TMPDIR})
            : (TMPDIR => 1);
        my $rt_dir = tempdir('i3-ref-XXXXX', @tmpdir_opt, CLEANUP => 1);
        chmod 0700, $rt_dir;
        push @ref_temp_dirs, $rt_dir;

        my $sock_path = "$rt_dir/i3-ipc.sock";
        my $cfg_text = _prepare_i3_config($raw_config, $sock_path);
        my ($fh, $tmpfile) = tempfile('i3-cfg-XXXXX', @tmpdir_opt, UNLINK => 1);
        print $fh $cfg_text;
        close($fh);

        my $logfile = (defined($ENV{OUTDIR}) && defined($ENV{TESTNAME}))
            ? "$ENV{OUTDIR}/i3-ref-log-$ENV{TESTNAME}"
            : "$rt_dir/i3.log";

        my $i3_bin = $ENV{I3_REF_BIN} // '/usr/bin/i3';

        if ($args{validate_config}) {
            my $pid = fork();
            $tester->BAIL_OUT("fork failed: $!") unless defined $pid;
            if ($pid == 0) {
                open(STDOUT, '>', $logfile) or POSIX::_exit(126);
                open(STDERR, '>&STDOUT') or POSIX::_exit(126);
                exec($i3_bin, '-C', '-c', $tmpfile) or POSIX::_exit(127);
            }
            waitpid($pid, 0);
            undef $ref_i3_pid;
            return ${^CHILD_ERROR_NATIVE};
        }

        $SIG{CHLD} = 'DEFAULT';
        my $pid = fork();
        $tester->BAIL_OUT("fork failed: $!") unless defined $pid;
        if ($pid == 0) {
            open(STDIN, '<', '/dev/null');
            open(STDOUT, '>', $logfile) or POSIX::_exit(126);
            open(STDERR, '>&STDOUT') or POSIX::_exit(126);
            exec($i3_bin, '-c', $tmpfile) or POSIX::_exit(127);
        }

        $ref_i3_pid = $pid;
        $ref_i3_sock = $sock_path;
        $ENV{I3SOCK} = $sock_path;

        my $deadline = clock_gettime(CLOCK_MONOTONIC) + 10.0;
        my $ready = 0;
        while (clock_gettime(CLOCK_MONOTONIC) < $deadline) {
            my $dead = waitpid($ref_i3_pid, WNOHANG);
            if ($dead == $ref_i3_pid) {
                my $errlog = eval { i3test::Util::slurp($logfile) } // '';
                undef $ref_i3_pid;
                $tester->BAIL_OUT("i3 exited prematurely:\n$errlog");
            }
            if (-S $sock_path) {
                my $ok = eval { AnyEvent::I3::i3($sock_path)->send_tick('i3-init')->recv; 1 };
                if ($ok) {
                    $ready = 1;
                    last;
                }
            }
            sleep(0.02);
        }

        if (!$ready) {
            my $errlog = eval { i3test::Util::slurp($logfile) } // '';
            i3test::exit_forcefully($ref_i3_pid, 'KILL') if defined $ref_i3_pid;
            $tester->BAIL_OUT("Timed out waiting for i3 IPC socket:\n$errlog");
        }

        $SIG{CHLD} = sub {
            local ($!, $?);
            return unless defined $ref_i3_pid;
            my $child = waitpid($ref_i3_pid, WNOHANG);
            if ($child == $ref_i3_pid) {
                warn "i3 ($ref_i3_pid) died, exiting!";
                exit 1;
            }
        };

        if ($args{dont_block}) {
            my $cv = AnyEvent->condvar;
            $cv->send(1);
            return $cv;
        }
        return $ref_i3_pid;
    };

    *i3test::exit_gracefully = sub {
        my ($pid, $socketpath) = @_;
        $pid //= $ref_i3_pid;
        $socketpath ||= i3test::get_socket_path();
        local $SIG{CHLD};
        if (defined($pid)) {
            if (defined($socketpath) && -S $socketpath) {
                eval { AnyEvent::I3::i3($socketpath)->command('exit')->recv; };
                for (1 .. 50) {
                    my $res = waitpid($pid, WNOHANG);
                    last if $res == $pid || $res == -1;
                    sleep(0.05);
                }
            }
            if (waitpid($pid, WNOHANG) == 0) {
                kill('TERM', $pid);
                sleep(0.2);
            }
            if (waitpid($pid, WNOHANG) == 0) {
                kill('KILL', $pid);
                waitpid($pid, 0);
            }
        }
        undef $ref_i3_pid if defined($ref_i3_pid) && (!defined($pid) || $pid == $ref_i3_pid);
        return 1;
    };

    *i3test::exit_forcefully = sub {
        my ($pid, $signal) = @_;
        $pid //= $ref_i3_pid;
        $signal ||= 'TERM';
        local $SIG{CHLD};
        if (defined($pid)) {
            kill($signal, $pid);
            for (1 .. 25) {
                last if waitpid($pid, WNOHANG) != 0;
                sleep(0.1);
            }
            if (waitpid($pid, WNOHANG) == 0) {
                kill('KILL', $pid);
                waitpid($pid, 0);
            }
        }
        undef $ref_i3_pid if defined($ref_i3_pid) && (!defined($pid) || $pid == $ref_i3_pid);
        return 1;
    };

    my $orig_open_window = \&i3test::open_window;
    *i3test::open_window = sub {
        my %call_args = (@_ == 1 && ref($_[0]) eq 'HASH') ? %{$_[0]} : @_;
        my $win = $orig_open_window->(@_);
        if (LockstepRecorder::enabled() && defined($win) && !$call_args{dont_map}) {
            LockstepRecorder::record_open($win);
        }
        return $win;
    };

    my $orig_cmd = \&i3test::cmd;
    *i3test::cmd = sub {
        my (@args) = @_;
        my $res = $orig_cmd->(@args);
        if (LockstepRecorder::enabled() && @args && defined($args[0])) {
            LockstepRecorder::record_cmd($args[0]);
        }
        return $res;
    };

    my $orig_cmd_nosync = \&i3test::cmd_nosync;
    *i3test::cmd_nosync = sub {
        my (@args) = @_;
        my $res = $orig_cmd_nosync->(@args);
        if (LockstepRecorder::enabled() && @args && defined($args[0])) {
            LockstepRecorder::record_cmd($args[0]);
        }
        return $res;
    };

    *i3test::import = sub {
        my ($class, %args) = @_;
        my $pkg = caller;

        LockstepRecorder::install_hooks();

        $ref_i3_autostart = delete($args{i3_autostart}) // 1;
        my $i3_config = delete($args{i3_config}) // '-default';

        if ($ref_i3_autostart) {
            i3test::launch_with_config($i3_config);
        }

        if (defined($ENV{DISPLAY}) && length($ENV{DISPLAY})) {
            $i3test::x ||= i3test::X11->new;
            $i3test::x->warp_pointer(
                0,
                $i3test::x->get_root_window(),
                0, 0, 0, 0, 0, 0
            );
            $i3test::x->get_input_focus_reply($i3test::x->get_input_focus()->{sequence});
        }

        my $test_more_args = '';
        $test_more_args = join(' ', 'qw(', %args, ')') if keys %args;
        local $@;
        eval <<"__";
package $pkg;
use Test::More $test_more_args;
use Data::Dumper;
use AnyEvent::I3;
use Time::HiRes qw(sleep);
use i3test::Test;
__
        $tester->BAIL_OUT("$@") if $@;
        require feature;
        require strict;
        require warnings;
        feature->import(':5.10');
        strict->import;
        warnings->import;

        @_ = ($class);
        goto \&Exporter::import;
    };
}

1;
