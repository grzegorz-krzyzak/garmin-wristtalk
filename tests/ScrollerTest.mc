// SPDX-License-Identifier: Apache-2.0
import Toybox.Lang;
import Toybox.Test;

// Where the view goes when the conversation's start moves (Scroller.follow): with a reply that came
// it moves to show it, unless the user has scrolled since the command - then what they see stays.
// The view's start on the screen = base - scroll.

(:test)
function theViewFollowsTheReplyWhenTheUserHasNotScrolled(logger as Test.Logger) as Boolean {
    var scroller = new Scroller();
    scroller.follow(0);         // the command, the dots under it
    scroller.follow(40);        // the reply came: the view starts 40 px further down
    Test.assertEqual(scroller.scroll, 0);
    Test.assertEqual(40 - scroller.scroll, 40);
    return true;
}

(:test)
function aUserWhoScrolledBeforeTheReplyKeepsWhatTheySee(logger as Test.Logger) as Boolean {
    var scroller = new Scroller();
    scroller.follow(0);
    scroller.drag(30);          // back to earlier messages: the view starts at 0 - 30
    scroller.follow(40);        // the reply came
    Test.assertEqual(40 - scroller.scroll, -30);
    scroller.lines(1);          // DOWN a line moves on from there
    Test.assertEqual(40 - scroller.scroll, -30 + scroller.lineHeight);
    return true;
}

(:test)
function aNewCommandFollowsAgain(logger as Test.Logger) as Boolean {
    var scroller = new Scroller();
    scroller.follow(0);
    scroller.drag(30);
    scroller.reset();           // the next command
    scroller.follow(100);
    scroller.follow(140);       // its reply
    Test.assertEqual(scroller.scroll, 0);
    return true;
}
