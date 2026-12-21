// SPDX-License-Identifier: Apache-2.0
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;

//! Where everything on the screen goes, in whole pixels: worked out once from what the screen is (its
//! size, its shape, the height of its smallest font line), then drawn from by the view and the bubbles.
//!
//! One set of formulas for every screen. A screen the formulas do not suit gets its own small style sheet
//! (`resources-<device>/layout.mss` or `resources-<shape>-<w>x<h>/layout.mss`) with a correction in
//! pixels for the value it needs; the compiler picks the sheet for each watch, so the code has no case
//! for any model. One style class per value: a sheet replaces a class whole, so a class per value lets
//! a sheet correct one value and leave the rest as computed.
//!
//! Every value is a whole pixel: a fraction is cut down when drawn, so a shape centred by halves lands a
//! pixel off - on one screen size or another.
class Layout {

    // Proportions of the screen (set on the fēnix 8 Solar 51 mm, 280 x 280)
    const STATUS_OF_H = 0.09;      // the status line's top
    const ICON_OF_H = 0.032;       // the reply-mode icon's centre - above the status line and the watch's
                                   // own microphone (at 0.045 it touched it, at 0.028 the screen's edge)
    const CONTENT_OF_H = 0.86;     // the notices' area ends here
    const TALK_OF_H = 0.83;        // the conversation ends here, higher: the screen is wider there, so the
                                   // bubbles' sides stay where they were drawn (36 / 241 on the Solar 51)
                                   // and keep clear of the round edge (at 0.86 they had to move in to 45 /
                                   // 235, a reply and a command then almost one under the other)
    const LINE_OF_CHORD = 0.7;     // the header line's length, of the screen's width at its height
    const MARK_OF_LINE = 0.45;     // a notice mark's ring radius, of the line height (larger drew more eye
                                   // than the message)
    const MARK_MIN = 12;           // ...but not smaller (11 was cramped)
    const MARK_THICK_FROM = 17;    // a ring this large gets the thicker pen
    // The sizes drawn in pixels (gaps, the bubbles' padding and corners, the "typing" dots) were set on the
    // fēnix 8 Solar 51 mm, whose FONT_XTINY line is 22 px (measured in the simulator, SDK 9.3); elsewhere
    // they grow with the line (454 AMOLED: 37 px), so a bubble keeps its proportions to its text
    const BASE_LINE = 22.0;

    var width as Number;
    var height as Number;
    var round as Boolean;
    var centreX as Number;
    var lineHeight as Number;      // FONT_XTINY, the font of the status, the bubbles and the notices

    // The header: the status (or a title), the reply-mode icon above it, the thin line under it
    var statusY as Number;
    var iconY as Number;
    var iconScale as Float;        // the reply-mode icon's size: 1 on the fēnix 8 Solar 51 mm, with the line
    var headerLineY as Number;
    var headerLineHalf as Number;

    // The area under the header: the conversation, or a notice in its middle
    var contentTop as Number;
    var contentBottom as Number;
    var talkBottom as Number;      // the conversation's area ends here (`contentTop` to this)

    // A notice's mark and the gaps of its block
    var markRadius as Number;
    var markPen as Number;
    var markGap as Number;
    var hintGap as Number;

    // The bubbles: the widest text line, the reply's left side, the command's right side (a little in
    // from the mirror, so that its top corner clears the START hint when it scrolls under it)
    var bubbleText as Number;
    var replyLeft as Number;
    var commandRight as Number;
    var dividerRight as Number;
    var bubblePad as Number;       // text from the bubble's edge
    var bubbleRadius as Number;    // the bubble's corners (and the pairing button's)
    var bubbleGap as Number;       // between two bubbles
    var dividerGap as Number;      // "New conversation" from the thin lines on its sides
    var edgeGap as Number = 2;     // a bubble's corner keeps this far from the round screen's edge

    // The "typing" dots: their bubble, the step between the three, a dot's radius
    var dotsWidth as Number;
    var dotsHeight as Number;
    var dotsStep as Number;
    var dotRadius as Number;

    // The pairing button's text from its edge, across and down
    var buttonPadX as Number;
    var buttonPadY as Number;
    var buttonGap as Number;       // the pairing button under the hint above it

    // The scroll bar on the left bezel
    var scrollX as Number;
    var scrollTop as Number;
    var scrollLength as Number;

    // The START hint's top left corner: the watch's own place for it (`ofThisWatch`); the hint itself is
    // the watch's own picture (`Rez.Drawables.StartHint`)
    var hintX as Number = 0;
    var hintY as Number = 0;

    // Text blocks: their width, their most height
    var textWide as Number;
    var noticeWide as Number;
    var noticeHintWide as Number;
    var textTall as Number;
    var noticeTall as Number;

    // The pairing screens and the empty idle screen
    var pairCodeY as Number;
    var pairConfirmY as Number;
    var pairOpenY as Number;
    var pairOpenHintY as Number;
    var pairNoticeY as Number;
    var pressStartY as Number;

    //! The layout of this watch's screen: the formulas, then this watch's corrections (`layout.mss`)
    static function ofThisWatch() as Layout {
        var layout = new Layout(Capabilities.screenWidth(), Capabilities.screenHeight(),
            Capabilities.hasRoundScreen(), Graphics.getFontHeight(Graphics.FONT_XTINY));
        layout.hintX = Rez.Styles.system_loc__hint_button_right_top.x;
        layout.hintY = Rez.Styles.system_loc__hint_button_right_top.y;
        layout.correct();
        return layout;
    }

    //! The formulas alone - the unit tests try them on every screen size
    function initialize(screenWidth as Number, screenHeight as Number, roundScreen as Boolean,
            smallLine as Number) {
        width = screenWidth;
        height = screenHeight;
        round = roundScreen;
        centreX = width / 2;
        lineHeight = smallLine;

        var k = lineHeight / BASE_LINE;   // the drawn sizes' scale: 1 on the fēnix 8 Solar 51 mm

        statusY = px(height * STATUS_OF_H);
        iconY = px(height * ICON_OF_H);
        iconScale = k.toFloat();
        headerLineY = statusY + lineHeight + px(4 * k);
        headerLineHalf = px(chordHalf(headerLineY) * LINE_OF_CHORD);
        contentTop = headerLineY + px(6 * k);
        contentBottom = px(height * CONTENT_OF_H);
        talkBottom = px(height * TALK_OF_H);

        var r = px(lineHeight * MARK_OF_LINE);
        markRadius = r < MARK_MIN ? MARK_MIN : r;
        markPen = markRadius >= MARK_THICK_FROM ? 3 : 2;
        markGap = px(8 * k);
        hintGap = px(6 * k);

        bubbleText = px(width * 0.6);
        replyLeft = px(width * 0.13);
        commandRight = px(width * 0.86);
        dividerRight = px(width * 0.87);
        bubblePad = px(6 * k);
        bubbleRadius = px(8 * k);
        bubbleGap = px(8 * k);
        dividerGap = px(6 * k);
        dotsWidth = px(56 * k);
        dotsHeight = px(24 * k);
        dotsStep = px(14 * k);
        dotRadius = px(3 * k);
        buttonPadX = px(12 * k);
        buttonPadY = px(4 * k);
        buttonGap = px(4 * k);

        scrollX = px(width * 0.09);
        scrollTop = px(height * 0.27);
        scrollLength = px(height * 0.46);

        textWide = px(width * 0.74);
        noticeWide = px(width * 0.72);
        noticeHintWide = px(width * 0.7);
        textTall = px(height * 0.4);
        noticeTall = px(height * 0.3);

        pairCodeY = px(height * 0.38);
        pairConfirmY = px(height * 0.55);
        pairOpenY = px(height * 0.34);
        pairOpenHintY = px(height * 0.62);
        pairNoticeY = px(height * 0.35);
        pressStartY = px(height * 0.42);
        clearTheEdge();
    }

    //! The bubbles' sides in from the round screen's edge where the area ends (its top and bottom,
    //! where a bubble is cut square), so that no bubble meets the bezel anywhere it can be. One place
    //! for every bubble: they do not move sideways as the conversation scrolls
    function clearTheEdge() as Void {
        var top = edgeAt(contentTop);
        var bottom = edgeAt(talkBottom);
        var inset = (top > bottom ? top : bottom) + edgeGap;
        if (replyLeft < inset) {
            replyLeft = inset;
        }
        if (commandRight > width - inset) {
            commandRight = width - inset;
        }
        if (dividerRight > width - inset) {
            dividerRight = width - inset;
        }
    }

    //! This watch's corrections, in pixels: 0 in `resources/layout.mss`, other where a screen needs it
    function correct() as Void {
        statusY += Rez.Styles.tune_status_y.px;
        iconY += Rez.Styles.tune_icon_y.px;
        headerLineY += Rez.Styles.tune_header_line_y.px;
        contentTop += Rez.Styles.tune_content_top.px;
        contentBottom += Rez.Styles.tune_content_bottom.px;
        talkBottom += Rez.Styles.tune_talk_bottom.px;
        markRadius += Rez.Styles.tune_mark_radius.px;
        markPen = markRadius >= MARK_THICK_FROM ? 3 : 2;
        replyLeft += Rez.Styles.tune_reply_left.px;
        commandRight += Rez.Styles.tune_command_right.px;
        bubbleText += Rez.Styles.tune_bubble_text.px;
        scrollX += Rez.Styles.tune_scroll_x.px;
        clearTheEdge();
    }

    //! Half the visible width at height y: the round screen's chord, the full width on a rectangle
    function chordHalf(y as Numeric) as Float {
        var r = width / 2.0;
        if (!round) {
            return r;
        }
        var d = r - y;
        var squared = r * r - d * d;
        return squared > 0 ? Math.sqrt(squared).toFloat() : 0.0;
    }

    //! Where the visible screen starts at height y, from the left edge (0 on a rectangle)
    function edgeAt(y as Numeric) as Number {
        return px(width / 2.0 - chordHalf(y));
    }

    //! A length or a place in whole pixels, rounded
    static function px(value as Numeric) as Number {
        return Math.round(value).toNumber();
    }
}
