// SPDX-License-Identifier: Apache-2.0
import Toybox.Lang;
import Toybox.WatchUi;

//! What the buttons mean, as pure functions - the delegate only stamps the presses. Measured on the
//! fēnix 8 Solar 51 mm: START reaches only `onKeyPressed`, and a tap on the screen arrives as the same
//! select as START, so a select is START only right after START's own press. Another button family is
//! measured first and gets its case in `InputTest`.
module Input {

    const PRESS_WINDOW_MS = 1500;   // a select or a page this soon after a press came from that press

    //! START's key on this button family - not UP, DOWN or BACK: a tap right after those is a tap
    function isStart(key as Number) as Boolean {
        return key == WatchUi.KEY_ENTER;
    }

    //! A select or a page at `now` came from a button pressed at `pressedAt`, not from the screen
    function fromPress(pressedAt as Number, now as Number) as Boolean {
        return now - pressedAt < PRESS_WINDOW_MS;
    }
}
