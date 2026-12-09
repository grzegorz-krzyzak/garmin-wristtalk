// SPDX-License-Identifier: Apache-2.0
import Toybox.Lang;
import Toybox.Test;
import Toybox.WatchUi;

// What the buttons mean, per button family - each family measured on its watch before it joins the
// manifest. "final" goes only from START, so START must be told apart from a tap.

(:test)
function onTheFenix8OnlyStartsKeyIsStart(logger as Test.Logger) as Boolean {
    Test.assert(Input.isStart(WatchUi.KEY_ENTER));
    Test.assert(!Input.isStart(WatchUi.KEY_UP));
    Test.assert(!Input.isStart(WatchUi.KEY_DOWN));
    Test.assert(!Input.isStart(WatchUi.KEY_ESC));
    return true;
}

(:test)
function aSelectComesFromThePressOnlyWithinTheWindow(logger as Test.Logger) as Boolean {
    Test.assert(Input.fromPress(1000, 1000));
    Test.assert(Input.fromPress(1000, 1000 + Input.PRESS_WINDOW_MS - 1));
    Test.assert(!Input.fromPress(1000, 1000 + Input.PRESS_WINDOW_MS));
    // Never pressed since the app opened
    Test.assert(!Input.fromPress(-10000, 0));
    return true;
}
