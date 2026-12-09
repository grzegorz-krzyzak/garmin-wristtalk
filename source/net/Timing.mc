// SPDX-License-Identifier: Apache-2.0
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;

//! The watch's clock in ms: Connect IQ gives it in whole seconds only. The app's ms counter is tied to
//! the change of a second, seen between two looks (the ticks, the requests): the boundary lies in the
//! gap between them, the middle of the narrowest gap so far is taken - half the gap either way
module WatchClock {

    const MAX_GAP_MS = 200;      // a wider gap only: no clock time sent

    var lastSec as Number? = null;
    var lastAt as Number = 0;
    var epochMs as Long? = null;  // a second's start ...
    var at as Number = 0;         // ... at this counter value
    var gap as Number = 0x7fffffff;

    function look(now as Number) as Void {
        lookAt(now, Time.now().value());
    }

    //! `sec`: the clock in seconds since 1970 at `now` (apart for the tests). The clock set anew (the
    //! phone or GPS) moves it away from what the counter says: tied again from scratch
    function lookAt(now as Number, sec as Number) as Void {
        var known = ms(now);
        if (known != null && (known / 1000 - sec).abs() > 1) {
            forget();
        }
        var last = lastSec;
        if (last != null && sec == last + 1 && now - lastAt < gap) {
            gap = now - lastAt;
            epochMs = sec.toLong() * 1000;
            at = now - gap / 2;
        }
        lastSec = sec;
        lastAt = now;
    }

    //! The clock in ms since 1970 at the counter's `now`; null until tied closely enough
    function ms(now as Number) as Long? {
        var base = epochMs;
        return base == null || gap > MAX_GAP_MS ? null : base + (now - at);
    }

    function forget() as Void {
        epochMs = null;
        gap = 0x7fffffff;
    }
}

//! One command's timing for Home Assistant (optional headers the integration logs): the ms since its
//! START, the watch's clock, the round trip of its previous request and the press that ended listening
class CommandTiming {

    var startedAt as Number;
    var endMs as Number = -1;
    var lastRtt as Number = -1;

    function initialize(startedAt as Number) {
        self.startedAt = startedAt;
    }

    function addTo(headers as Dictionary, now as Number, final as Boolean) as Void {
        WatchClock.look(now);
        headers["X-WT-Ms"] = (now - startedAt).toString();
        var clock = WatchClock.ms(now);
        if (clock != null) {
            headers["X-WT-Time"] = clock.toString();
        }
        if (lastRtt >= 0) {
            headers["X-WT-Rtt"] = lastRtt.toString();
        }
        if (final && endMs >= 0) {
            headers["X-WT-End-Ms"] = endMs.toString();
        }
    }
}

//! A request's answer: its round trip goes into its command's timing, then the answer goes on
class TimedAnswer {

    private var _timing as CommandTiming;
    private var _sentAt as Number;
    private var _done as Method(result as Result) as Void;

    function initialize(timing as CommandTiming, sentAt as Number, done as Method(result as Result) as Void) {
        _timing = timing;
        _sentAt = sentAt;
        _done = done;
    }

    function onResult(result as Result) as Void {
        _timing.lastRtt = System.getTimer() - _sentAt;
        _done.invoke(result);
    }
}
