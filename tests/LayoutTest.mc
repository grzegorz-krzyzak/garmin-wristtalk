// SPDX-License-Identifier: Apache-2.0
import Toybox.Lang;
import Toybox.Test;

// The layout's formulas on every screen WristTalk may run on: the same rules must hold on each, so a
// new screen size needs no numbers of its own. The line heights are each screen's FONT_XTINY as the
// simulator gives it (SDK 9.3); the corrections of `layout.mss` are not in these - the formulas alone.

function screens() as Array<Layout> {
    return [
        new Layout(260, 260, true, 21),     // MIP 260 - fēnix 8 Solar 47 mm
        new Layout(280, 280, true, 22),     // MIP 280 - the fēnix 8 Solar 51 mm
        new Layout(390, 390, true, 30),     // AMOLED 390 - Forerunner 70
        new Layout(416, 416, true, 34),     // AMOLED 416 - fēnix 8 43 mm
        new Layout(454, 454, true, 37),     // AMOLED 454 - fēnix 8 47 / 51 mm
        new Layout(466, 466, true, 37),     // AMOLED 466 - fēnix 9 Pro 51 mm
        new Layout(448, 486, false, 37)     // the Venu X1, a rectangle
    ] as Array<Layout>;
}

(:test)
function theHeaderAndTheContentAreaKeepTheirOrderOnEveryScreen(logger as Test.Logger) as Boolean {
    var all = screens();
    for (var i = 0; i < all.size(); i++) {
        var l = all[i];
        Test.assert(l.iconY < l.statusY);
        Test.assert(l.statusY + l.lineHeight < l.headerLineY);
        Test.assert(l.headerLineY < l.contentTop);
        Test.assert(l.contentTop < l.contentBottom);
        Test.assert(l.contentBottom < l.height);
        Test.assert(l.contentTop < l.talkBottom);
        Test.assert(l.talkBottom <= l.contentBottom);
        // The header line ends inside the visible screen at its height
        Test.assert(l.headerLineHalf <= l.chordHalf(l.headerLineY));
    }
    return true;
}

(:test)
function aNoticeWithItsHintFitsTheAreaOnEveryScreen(logger as Test.Logger) as Boolean {
    var all = screens();
    for (var i = 0; i < all.size(); i++) {
        var l = all[i];
        // The longest notice: three lines of message, two of what to do
        var block = 2 * l.markRadius + l.markGap + 3 * l.lineHeight + l.hintGap + 2 * l.lineHeight;
        Test.assert(block <= l.contentBottom - l.contentTop);
        Test.assert(l.markRadius >= l.MARK_MIN);
        Test.assert(l.markPen == 2 || l.markPen == 3);
        // The ring with its pen is narrower than a line of text is tall twice over - it does not
        // outweigh the message
        Test.assert(2 * l.markRadius + l.markPen <= 2 * l.lineHeight);
    }
    return true;
}

(:test)
function theWidestBubblesFitBetweenTheirSidesOnEveryScreen(logger as Test.Logger) as Boolean {
    var all = screens();
    for (var i = 0; i < all.size(); i++) {
        var l = all[i];
        var widest = l.bubbleText + 2 * l.bubblePad;
        Test.assert(l.replyLeft + widest <= l.width);
        Test.assert(l.commandRight - widest >= 0);
        Test.assert(l.replyLeft < l.commandRight);
    }
    return true;
}

(:test)
function theBubblesSidesClearTheRoundEdgeWhereverABubbleIs(logger as Test.Logger) as Boolean {
    var all = screens();
    for (var i = 0; i < all.size(); i++) {
        var l = all[i];
        // A bubble's corners reach the area's top and bottom at most (cut square there); the round
        // edge is furthest in at one of the two
        var top = l.edgeAt(l.contentTop);
        var bottom = l.edgeAt(l.talkBottom);
        var edge = top > bottom ? top : bottom;
        var widest = l.bubbleText + 2 * l.bubblePad;
        Test.assert(Bubbles.bubbleLeft(l, false, widest) >= edge + l.edgeGap);
        Test.assert(Bubbles.bubbleLeft(l, true, widest) + widest <= l.width - edge - l.edgeGap);
        Test.assert(l.dividerRight <= l.width - edge - l.edgeGap);
    }
    return true;
}

(:test)
function theSidesOnTheSolar51(logger as Test.Logger) as Boolean {
    // The fēnix 8 Solar 51 mm: the conversation ends at 232, where the edge is 34 px in - the sides stay
    // where they were drawn, 36 / 241, a reply and a command 25 px apart
    var l = new Layout(280, 280, true, 22);
    Test.assertEqual(l.talkBottom, 232);
    Test.assertEqual(l.replyLeft, 36);
    Test.assertEqual(l.commandRight, 241);
    Test.assertEqual(l.dividerRight, 244);
    return true;
}

(:test)
function theEdgeIsTheRoundScreensOrNone(logger as Test.Logger) as Boolean {
    var all = screens();
    for (var i = 0; i < all.size(); i++) {
        var l = all[i];
        if (l.round) {
            Test.assertEqual(l.edgeAt(l.height / 2), 0);
            Test.assertEqual(l.edgeAt(0), l.centreX);
            // The same at the same distance from the middle, above and below
            Test.assertEqual(l.edgeAt(l.height / 2 - 50), l.edgeAt(l.height / 2 + 50));
        } else {
            Test.assertEqual(l.edgeAt(0), 0);
            Test.assertEqual(l.edgeAt(l.contentBottom), 0);
        }
    }
    return true;
}

(:test)
function theDrawnSizesAreTheSolar51sThereAndGrowWithTheLine(logger as Test.Logger) as Boolean {
    // On the fēnix 8 Solar 51 mm (22 px lines) the sizes it was drawn with
    var l = new Layout(280, 280, true, 22);
    Test.assertEqual(l.bubblePad, 6);
    Test.assertEqual(l.bubbleRadius, 8);
    Test.assertEqual(l.bubbleGap, 8);
    Test.assertEqual(l.dotsWidth, 56);
    Test.assertEqual(l.dotsHeight, 24);
    Test.assertEqual(l.dotsStep, 14);
    Test.assertEqual(l.dotRadius, 3);
    // On every screen the dots' bubble keeps its proportions to the text line: a line and a tenth tall
    // (24 / 22), the three dots inside it
    var all = screens();
    for (var i = 0; i < all.size(); i++) {
        var s = all[i];
        Test.assert((s.dotsHeight - s.lineHeight * 24 / 22).abs() <= 1);
        Test.assert(2 * s.dotsStep + 2 * s.dotRadius < s.dotsWidth);
        Test.assert(2 * s.dotRadius < s.dotsHeight);
    }
    return true;
}

(:test)
function theDividersAndTheButtonsGapsGrowWithTheLine(logger as Test.Logger) as Boolean {
    // On the fēnix 8 Solar 51 mm the gaps it was drawn with: "New conversation" 6 px from its lines, the
    // pairing button 4 px under its hint
    var l = new Layout(280, 280, true, 22);
    Test.assertEqual(l.dividerGap, 6);
    Test.assertEqual(l.buttonGap, 4);
    // Elsewhere never tighter than there, and a longer line never gets a smaller gap
    var all = screens();
    for (var i = 0; i < all.size(); i++) {
        var s = all[i];
        Test.assert(s.dividerGap >= 6);
        Test.assert(s.buttonGap >= 4);
        for (var j = 0; j < all.size(); j++) {
            var t = all[j];
            if (s.lineHeight > t.lineHeight) {
                Test.assert(s.dividerGap >= t.dividerGap);
                Test.assert(s.buttonGap >= t.buttonGap);
            }
        }
    }
    // On the 466 AMOLED of the fēnix 9 Pro 51 mm (37 px lines) they grow with it
    var amoled = new Layout(466, 466, true, 37);
    Test.assertEqual(amoled.dividerGap, 10);
    Test.assertEqual(amoled.buttonGap, 7);
    return true;
}
