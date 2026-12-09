// SPDX-License-Identifier: Apache-2.0
import Toybox.Lang;
import Toybox.System;
import Toybox.Timer;
import Toybox.WatchUi;

// The question's time before the app closes - the question says it too (one place to change it)
const IDLE_COUNTDOWN_MS = 10000;

//! Closing on idle: quiet for the set time minus the countdown, then the watch's own yes / no
//! question "Exit?" (the view shows it) for IDLE_COUNTDOWN_MS - yes closes at once, no keeps the
//! app open, no answer closes it. Also after an error.
class IdleClose {

    //! Seconds left while the question is up; 0 = not counting
    var countdown as Number = 0;
    //! When the idle time last started (System.getTimer)
    var armedAt as Number = 0;
    //! The idle time (or its countdown) is running, and for how long it was set (ms)
    var armed as Boolean = false;
    var armedFor as Number = 0;

    private var _timer as Timer.Timer = new Timer.Timer();
    private var _warnMs as Number = 0;
    private var _onWarning as Method() as Void;

    //! onWarning: the countdown starts (the conversation clears a popup and vibrates)
    function initialize(onWarning as Method() as Void) {
        _onWarning = onWarning;
    }

    function arm(ms as Number) as Void {
        _timer.stop();
        countdown = 0;
        armed = true;
        armedFor = ms;
        armedAt = System.getTimer();
        _warnMs = IDLE_COUNTDOWN_MS;
        // The setting is 30 s at least (Settings.idleExitMs); a shorter time asks at once
        _timer.start(method(:onWarning), ms - _warnMs > 50 ? ms - _warnMs : 50, false);
    }

    function stop() as Void {
        _timer.stop();
        countdown = 0;
        armed = false;
    }

    function onWarning() as Void {
        countdown = _warnMs / 1000;
        _onWarning.invoke();
        _timer.start(method(:onCountdown), 1000, true);
        WatchUi.requestUpdate();
    }

    function onCountdown() as Void {
        countdown--;
        if (countdown <= 0) {
            exit();
        }
        WatchUi.requestUpdate();
    }

    function exit() as Void {
        System.exit();
    }
}
