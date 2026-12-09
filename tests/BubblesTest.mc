// SPDX-License-Identifier: Apache-2.0
import Toybox.Lang;
import Toybox.Test;

// Where the conversation view starts (Bubbles.startAt, To do 21): the latest command at the top,
// unless it is taller than the screen - then the first lines of what follows show at the bottom.
// Pixels from the conversation's top; area = the height of the conversation area.

(:test)
function aCommandThatFitsStaysAtTheTop(logger as Test.Logger) as Boolean {
    // Command at 100, 60 px tall, its reply from 68 px later: 40 px of the reply fit in a 200 px area
    Test.assertEqual(Bubbles.startAt(100, 168, 40, 200), 100);
    // Exactly at the edge: no move
    Test.assertEqual(Bubbles.startAt(100, 260, 40, 200), 100);
    return true;
}

(:test)
function aCommandTallerThanTheScreenShowsTheReplysStart(logger as Test.Logger) as Boolean {
    // Command at 100, the reply from 400: the view starts so that 40 px of the reply end the area
    Test.assertEqual(Bubbles.startAt(100, 400, 40, 200), 240);
    // The reply's start is then 160 px down the area, its 40 px end at the bottom
    var start = Bubbles.startAt(100, 400, 40, 200);
    Test.assertEqual(400 - start + 40, 200);
    return true;
}

(:test)
function nothingAfterTheCommandKeepsItAtTheTop(logger as Test.Logger) as Boolean {
    // The command alone (no dots yet, no reply): its start shows, as before
    Test.assertEqual(Bubbles.startAt(100, -1, 0, 200), 100);
    return true;
}

// The fēnix 8 Solar 51 mm's layout: 22 px lines, 6 px padding, 24 px dots (the formulas alone)
function solar51() as Layout {
    return new Layout(280, 280, true, 22);
}

(:test)
function theDotsCountAsTheReply(logger as Test.Logger) as Boolean {
    // "Typing" dots under a tall command: they show whole at the bottom (when the reply comes, the
    // view moves on by what its first lines need beyond the dots)
    var dotsHeight = solar51().dotsHeight;
    var dots = Bubbles.startAt(0, 500, dotsHeight, 200);
    Test.assertEqual(dots, 500 + dotsHeight - 200);
    return true;
}

(:test)
function aReplyThatFitsTheAreaShowsWholeATallerOneItsFirstTwoLines(logger as Test.Logger) as Boolean {
    var l = solar51();
    var h = l.lineHeight;
    var pad = l.bubblePad;
    // Up to the area's height: the whole bubble, its bottom padding and corners too
    Test.assertEqual(Bubbles.shownHeight(l, ITEM_TEXT, 1, 200), h + 2 * pad);
    Test.assertEqual(Bubbles.shownHeight(l, ITEM_TEXT, 3, 200), 3 * h + 2 * pad);
    Test.assertEqual(Bubbles.shownHeight(l, ITEM_TEXT, 9, 9 * h + 2 * pad), 9 * h + 2 * pad);
    // Taller than the area: two lines under the top padding, the rest below the edge
    Test.assertEqual(Bubbles.shownHeight(l, ITEM_TEXT, 10, 200), 2 * h + pad);
    // The grey note has no bubble; the dots show whole
    Test.assertEqual(Bubbles.shownHeight(l, ITEM_NOTE, 1, 200), h);
    Test.assertEqual(Bubbles.shownHeight(l, ITEM_DOTS, 0, 200), l.dotsHeight);
    return true;
}

// The last bubble whole: command at 0, its reply from 68 px; area 200 px; 22 px lines, 6 px padding

(:test)
function aReplyThatFitsWithItsCommandLeavesTheCommandAtTheTop(logger as Test.Logger) as Boolean {
    // A 3-line reply: 78 px, ends at 146 - both whole, nothing moves
    var shown = Bubbles.shownHeight(solar51(), ITEM_TEXT, 3, 200);
    Test.assertEqual(shown, 78);
    Test.assertEqual(Bubbles.startAt(0, 68, shown, 200), 0);
    return true;
}

(:test)
function aReplyThatFitsOnlyWithoutItsCommandMovesTheCommandUp(logger as Test.Logger) as Boolean {
    // A 7-line reply: 166 px from 68 ends at 234 - the view starts 34 px down, the reply whole at the
    // bottom, the command's first 34 px above the area
    var shown = Bubbles.shownHeight(solar51(), ITEM_TEXT, 7, 200);
    Test.assertEqual(shown, 166);
    Test.assertEqual(Bubbles.startAt(0, 68, shown, 200), 34);
    return true;
}

(:test)
function aReplyTallerThanTheAreaShowsItsFirstLinesAsBefore(logger as Test.Logger) as Boolean {
    // 12 lines: 276 px, more than the area - its first two lines under the command, the cut says
    // "scroll on"; the command stays at the top
    var l = solar51();
    var shown = Bubbles.shownHeight(l, ITEM_TEXT, 12, 200);
    Test.assertEqual(shown, 2 * l.lineHeight + l.bubblePad);
    Test.assertEqual(Bubbles.startAt(0, 68, shown, 200), 0);
    return true;
}
