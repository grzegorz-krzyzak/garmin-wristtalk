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

(:test)
function theDotsCountAsTheReply(logger as Test.Logger) as Boolean {
    // "Typing" dots under a tall command: they show whole at the bottom (when the reply comes, the
    // view moves on by what its first lines need beyond the dots)
    var dots = Bubbles.startAt(0, 500, Bubbles.DOTS_HEIGHT, 200);
    Test.assertEqual(dots, 500 + Bubbles.DOTS_HEIGHT - 200);
    return true;
}

(:test)
function aShortReplyShowsWholeALongOneItsFirstTwoLines(logger as Test.Logger) as Boolean {
    var h = 20;
    var pad = Bubbles.PAD;
    // One line and exactly two: the whole bubble, its bottom padding and corners too
    Test.assertEqual(Bubbles.shownHeight(ITEM_TEXT, 1, h), h + 2 * pad);
    Test.assertEqual(Bubbles.shownHeight(ITEM_TEXT, 2, h), 2 * h + 2 * pad);
    // Three or more: two lines under the top padding, the rest below the edge
    Test.assertEqual(Bubbles.shownHeight(ITEM_TEXT, 3, h), 2 * h + pad);
    Test.assertEqual(Bubbles.shownHeight(ITEM_TEXT, 9, h), 2 * h + pad);
    // The grey note has no bubble; the dots show whole
    Test.assertEqual(Bubbles.shownHeight(ITEM_NOTE, 1, h), h);
    Test.assertEqual(Bubbles.shownHeight(ITEM_DOTS, 0, h), Bubbles.DOTS_HEIGHT);
    return true;
}
