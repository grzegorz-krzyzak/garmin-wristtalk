// SPDX-License-Identifier: Apache-2.0
import Toybox.Lang;
import Toybox.System;
import Toybox.Timer;
import Toybox.WatchUi;

// The question's time before the app closes - the question says it too (one place to change it)
const IDLE_COUNTDOWN_MS = 10000;
// Our menu with no action this long is no longer in use: the app's idle time runs under it (the menu stops it)
const MENU_IDLE_MS = 20000;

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
    //! The timer counts our menu's limit instead (the idle time stands still under the menu)
    var menu as Boolean = false;

    private var _timer as Timer.Timer = new Timer.Timer();
    private var _warnMs as Number = 0;
    private var _onWarning as Method() as Void;
    private var _onMenuIdle as (Method() as Void) or Null;
    //! Each second of the countdown, before it counts: the conversation checks the question is still up
    var onTick as (Method() as Void) or Null = null;

    //! onWarning: the countdown starts (the conversation clears a popup and vibrates)
    function initialize(onWarning as Method() as Void) {
        _onWarning = onWarning;
    }

    function arm(ms as Number) as Void {
        _timer.stop();
        countdown = 0;
        menu = false;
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
        menu = false;
    }

    //! Our menu's limit on the same timer (watches limit how many run): onMenuIdle after `ms` with no action
    function armMenu(ms as Number, onMenuIdle as Method() as Void) as Void {
        _timer.stop();
        countdown = 0;
        armed = false;
        menu = true;
        armedAt = System.getTimer();
        _onMenuIdle = onMenuIdle;
        _timer.start(method(:onMenuIdle), ms, false);
    }

    function onMenuIdle() as Void {
        if (!menu) {
            return;  // stopped or replaced meanwhile: a late fire does nothing
        }
        menu = false;
        var onMenuIdle = _onMenuIdle;
        if (onMenuIdle != null) {
            onMenuIdle.invoke();
        }
    }

    //! The countdown runs first, then the question is put up: a question the watch will not show (away from the
    //! screen) does not keep the app open
    function onWarning() as Void {
        countdown = _warnMs / 1000;
        _timer.start(method(:onCountdown), 1000, true);
        try {
            _onWarning.invoke();
        } catch (e) {
            // no question on screen: the countdown closes the app all the same
        }
        WatchUi.requestUpdate();
    }

    function onCountdown() as Void {
        var tick = onTick;
        if (tick != null) {
            tick.invoke();
            if (countdown == 0) {
                return;  // the countdown was stopped by it (the question gone: as "No")
            }
        }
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
