package i3test;
# Sway headless test harness shim wrapping stock i3test.pm.

use strict;
use warnings;
use v5.10;

use File::Basename qw(dirname);

my $I3_LIB;
BEGIN {
    $I3_LIB = $ENV{I3_TEST_LIB} // q(/rig/build/i3-test-lib);
    if (!grep { $_ eq $I3_LIB } @INC) {
        push @INC, $I3_LIB;
    }
    my $self_lib = dirname(__FILE__);
    unshift @INC, $self_lib unless grep { $_ eq $self_lib } @INC;
    require "$I3_LIB/i3test.pm";
}

require SwayRig::Config;
require SwayRig::IPC;
require SwayRig::X11;
require SwayRig::Process;
require SwayRig::Recorder;

my $tester = Test::Builder->new();
my $sway_autostart = 0;

SwayRig::IPC::install_hooks($tester);
SwayRig::IPC::register_cmd_hook(\&SwayRig::Recorder::record_ipc_cmd);
SwayRig::X11::install_hooks();
SwayRig::Process::register_lifecycle_hooks(
    before_launch => \&SwayRig::Recorder::stop_wf_recorder,
    after_launch  => \&SwayRig::Recorder::start_wf_recorder,
    before_stop   => \&SwayRig::Recorder::stop_wf_recorder,
);
SwayRig::Process::install_hooks($tester);

END {
    my $pid = SwayRig::Process::current_pid();
    return if !defined($pid) && !$sway_autostart;

    local $SIG{CHLD};
    local $?;

    SwayRig::Process::stop_shim();
    SwayRig::Recorder::stop_wf_recorder();

    if (defined($pid)) {
        i3test::exit_gracefully($pid);
    }
    SwayRig::X11::reset_window_state();
}

{
    no warnings qw(redefine once);

    *i3test::import = sub {
        my ($class, %args) = @_;
        my $pkg = caller;

        $sway_autostart = delete($args{i3_autostart}) // 1;
        my $i3_config = delete($args{i3_config}) // '-default';

        if ($sway_autostart) {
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
