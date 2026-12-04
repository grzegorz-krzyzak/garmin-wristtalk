import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;

enum ItemKind {
    ITEM_TEXT,
    ITEM_DOTS,
    ITEM_NOTE,
    ITEM_DIVIDER
}

//! Drawing of the conversation: chat bubbles (commands blue on the right, replies grey on the left),
//! "typing" dots, a grey note, the "new conversation" divider, the bezel scroll bar. Sizes and colours
//! for the fēnix 8 Solar 51 mm (MIP, 64 colours); another screen family gets its own constants.
module Bubbles {

    const COMMAND_BUBBLE = 0x0055AA;
    const REPLY_BUBBLE = 0x555555;
    const BUBBLE_TEXT = 0.6;   // widest text line, of the screen width
    const SIDE_LEFT = 0.13;    // the reply's left edge; the command's right edge mirrors it
    const SIDE_RIGHT = 0.87;
    // A command's right edge: a little in from the mirror of SIDE_LEFT, so that the bubble's top
    // corner clears the START hint's arc (the watch's own, 18..42 degrees) when it scrolls under it
    const COMMAND_RIGHT = 0.86;
    const PAD = 6;
    const RADIUS = 8;
    const GAP = 8;
    const DOTS_WIDTH = 56;
    const DOTS_HEIGHT = 24;
    const REPLY_LINES = 2;     // lines of the reply shown under a command taller than the screen

    // Wrapped lines by font and text: wrapping every bubble on every frame was too slow to follow a
    // finger dragging the conversation on the fēnix 8
    var _wrapped as Dictionary<String, Array<String>> = {} as Dictionary<String, Array<String>>;

    //! [kind, lines, right, fill, textColor]
    function textItem(dc as Dc, text as String, font as FontDefinition, right as Boolean, fill as Number,
            textColor as Number) as Array {
        var key = font.toString() + "|" + text;
        var lines = _wrapped[key];
        if (lines == null) {
            if (_wrapped.size() > 40) {
                _wrapped = {} as Dictionary<String, Array<String>>;
            }
            var wrapped = Graphics.fitTextToArea(text, font, dc.getWidth() * BUBBLE_TEXT, 10000, false);
            lines = split(wrapped != null ? wrapped : text);
            _wrapped[key] = lines;
        }
        return [ITEM_TEXT, lines, right, fill, textColor];
    }

    //! A grey line of text without a bubble (a command that got no reply)
    function noteItem(dc as Dc, text as String, font as FontDefinition) as Array {
        var item = textItem(dc, text, font, false, 0, Graphics.COLOR_LT_GRAY);
        item[0] = ITEM_NOTE;
        return item;
    }

    //! [kind, null, right, fill, pulse] - pulse: the three dots light up together instead of in turn
    function dotsItem(right as Boolean, fill as Number, pulse as Boolean) as Array {
        return [ITEM_DOTS, null, right, fill, pulse];
    }

    function dividerItem(dc as Dc, text as String, font as FontDefinition) as Array {
        return [ITEM_DIVIDER, [text], false, 0, Graphics.COLOR_DK_GRAY];
    }

    //! Where the view starts, in pixels from the conversation's top: the latest command at the top of
    //! the area - unless what follows it (the reply, its "typing" dots or the grey note; `nextTop` -1:
    //! nothing yet) would then start below the screen. Then the view moves down so that `nextShown`
    //! pixels of it show, the command's end above it; the command's start is up, a scroll away (To do
    //! 21: a command taller than the screen hid its reply)
    function startAt(anchorTop as Number, nextTop as Number, nextShown as Number, area as Number) as Number {
        if (nextTop < 0) {
            return anchorTop;
        }
        var needed = nextTop + nextShown - area;
        return needed > anchorTop ? needed : anchorTop;
    }

    //! How much of the item after the command must show (see `shownHeight`)
    function shownOf(dc as Dc, item as Array, font as FontDefinition) as Number {
        var lines = item[0] == ITEM_DOTS ? 0 : (item[1] as Array).size();
        return shownHeight(item[0] as Number, lines, dc.getFontHeight(font));
    }

    //! The dots whole; a reply of up to REPLY_LINES lines whole, with the bubble's bottom padding and
    //! corners; a longer one its first REPLY_LINES lines under the top padding, the rest below the edge
    function shownHeight(kind as Number, lines as Number, lineHeight as Number) as Number {
        if (kind == ITEM_DOTS) {
            return DOTS_HEIGHT;
        }
        var pad = kind == ITEM_TEXT ? PAD : 0;
        if (lines <= REPLY_LINES) {
            return lines * lineHeight + 2 * pad;
        }
        return REPLY_LINES * lineHeight + pad;
    }

    function itemHeight(dc as Dc, item as Array, font as FontDefinition) as Number {
        if (item[0] == ITEM_DOTS) {
            return DOTS_HEIGHT;
        }
        var lines = (item[1] as Array).size() * dc.getFontHeight(font);
        return item[0] == ITEM_TEXT ? lines + 2 * PAD : lines;
    }

    //! Top-aligned while it fits (nothing jumps). When it does not fit, the latest command (item
    //! `anchor`) stands right under the line below the status and its reply below it - the reply
    //! arriving does not push the command out of sight; a command taller than the screen moves up until
    //! the first lines of its reply (or the dots) show (`startAt`). `scroll` is in lines
    //! from there: positive = back to earlier messages (UP), negative = further down a long reply
    //! (DOWN), in pixels. Returns the scroll clamped to what the conversation allows.
    function drawConversation(dc as Dc, items as Array<Array>, font as FontDefinition, top as Numeric,
            bottom as Numeric, tick as Number, scroll as Number, anchor as Number) as Number {
        var tops = [] as Array<Number>;
        var total = 0;
        for (var i = 0; i < items.size(); i++) {
            total += i > 0 ? GAP : 0;
            tops.add(total);
            total += itemHeight(dc, items[i], font);
        }
        // Whole pixels: a fraction (h * 0.86) made the clip a pixel shorter than the scroll limit, and the
        // last bubble lost its bottom row when scrolled to the end
        var area = bottom.toNumber() - top.toNumber();
        var overflow = total > area ? (total - area).toNumber() : 0;
        var base = overflow;
        if (anchor >= 0 && anchor < tops.size()) {
            var next = anchor + 1 < items.size() ? anchor + 1 : -1;
            base = startAt(tops[anchor], next >= 0 ? tops[next] : -1,
                next >= 0 ? shownOf(dc, items[next], font) : 0, area);
        }
        if (base > overflow) {
            base = overflow;
        }
        var maxBack = base;
        var maxForward = overflow - base;
        if (scroll > maxBack) {
            scroll = maxBack;
        }
        if (scroll < -maxForward) {
            scroll = -maxForward;
        }
        var offset = base - scroll;
        if (offset < 0) {
            offset = 0;
        }
        if (offset > overflow) {
            offset = overflow;
        }
        dc.setClip(0, top, dc.getWidth(), area);
        for (var i = 0; i < items.size(); i++) {
            var y = top - offset + tops[i];
            var ih = itemHeight(dc, items[i], font);
            if (y + ih > top && y < bottom) {
                drawItem(dc, items[i], font, y, tick);
            }
        }
        dc.clearClip();
        if (overflow > 0) {
            drawScrollBar(dc, total, area, offset);
        }
        return scroll;
    }

    function drawItem(dc as Dc, item as Array, font as FontDefinition, y as Numeric, tick as Number) as Void {
        var kind = item[0];
        if (kind == ITEM_DOTS) {
            drawDotsBubble(dc, y, item[2] as Boolean, item[3] as Number, tick, item[4] as Boolean);
        } else if (kind == ITEM_TEXT) {
            drawBubble(dc, item[1] as Array<String>, font, y, item[2] as Boolean, item[3] as Number,
                item[4] as Number);
        } else {
            var lines = item[1] as Array<String>;
            var lineHeight = dc.getFontHeight(font);
            dc.setColor(item[4] as Number, Graphics.COLOR_TRANSPARENT);
            for (var k = 0; k < lines.size(); k++) {
                dc.drawText(dc.getWidth() / 2, y + k * lineHeight, font, lines[k], Graphics.TEXT_JUSTIFY_CENTER);
            }
            if (kind == ITEM_DIVIDER) {
                // A thin line on both sides of "new conversation"
                var tw = dc.getTextWidthInPixels(lines[0], font);
                var mid = y + lineHeight / 2;
                var w = dc.getWidth();
                dc.drawLine(w * SIDE_LEFT, mid, w / 2 - tw / 2 - 6, mid);
                dc.drawLine(w / 2 + tw / 2 + 6, mid, w * SIDE_RIGHT, mid);
            }
        }
    }

    //! A rounded bubble around the lines, against the right (command) or the left (reply) side
    function drawBubble(dc as Dc, lines as Array<String>, font as FontDefinition, top as Numeric,
            right as Boolean, fill as Number, textColor as Number) as Number {
        var lineHeight = dc.getFontHeight(font);
        var textWidth = 0;
        for (var i = 0; i < lines.size(); i++) {
            var lw = dc.getTextWidthInPixels(lines[i], font);
            if (lw > textWidth) {
                textWidth = lw;
            }
        }
        var bw = textWidth + 2 * PAD;
        var bh = lines.size() * lineHeight + 2 * PAD;
        var w = dc.getWidth();
        var left = right ? w * COMMAND_RIGHT - bw : w * SIDE_LEFT;
        dc.setColor(fill, Graphics.COLOR_TRANSPARENT);
        dc.fillRoundedRectangle(left, top, bw, bh, RADIUS);
        dc.setColor(textColor, Graphics.COLOR_TRANSPARENT);
        for (var i = 0; i < lines.size(); i++) {
            dc.drawText(left + PAD, top + PAD + i * lineHeight, font, lines[i], Graphics.TEXT_JUSTIFY_LEFT);
        }
        return bh.toNumber();
    }

    //! "Typing…": three dots lighting up in turn inside a small bubble where the text will appear
    function drawDotsBubble(dc as Dc, top as Numeric, right as Boolean, fill as Number, tick as Number,
            pulse as Boolean) as Void {
        var w = dc.getWidth();
        var left = right ? w * COMMAND_RIGHT - DOTS_WIDTH : w * SIDE_LEFT;
        dc.setColor(fill, Graphics.COLOR_TRANSPARENT);
        dc.fillRoundedRectangle(left, top, DOTS_WIDTH, DOTS_HEIGHT, RADIUS);
        // Typing: one dot lit after another. Pulse: all three light and dim together, 800 ms
        // each (ticks of 100 ms; 500 ms looked hurried while listening), a little larger when lit
        var active = (tick / 3) % 3;
        var lit = (tick / 8) % 2 == 0;
        for (var i = 0; i < 3; i++) {
            var on = pulse ? lit : i == active;
            dc.setColor(on ? Graphics.COLOR_WHITE : Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(left + DOTS_WIDTH / 2 + (i - 1) * 14, top + DOTS_HEIGHT / 2, pulse && on ? 4 : 3);
        }
    }

    //! Garmin-style scroll bar on the left bezel (the right side is the START hint)
    //! Where the visible part is, as a straight line - the watch's menus draw it so (a thin arc
    //! showed every stair step on this screen)
    function drawScrollBar(dc as Dc, total as Number, area as Numeric, offset as Numeric) as Void {
        var shown = area.toFloat() / total;
        drawScrollLine(dc, offset.toFloat() / total, shown);
    }

    //! A straight thin track with a thicker light thumb on it, left of the bubbles - as the
    //! watch's menus draw it: a straight line has no stair steps
    function drawScrollLine(dc as Dc, at as Float, shown as Float) as Void {
        var w = dc.getWidth();
        var h = dc.getHeight();
        var x = (w * 0.09).toNumber();
        var top = h * 0.27;
        var length = h * 0.46;
        dc.setColor(Graphics.COLOR_DK_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.fillRectangle(x, top, 1, length);
        var thumb = length * shown;
        if (thumb < 12) {
            thumb = 12;
        }
        var y = top + (length - thumb) * (shown < 1 ? at / (1 - shown) : 0);
        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.fillRectangle(x - 1, y, 3, thumb);
    }

    //! Half the width of the round screen at height y
    function chordHalf(dc as Dc, y as Numeric) as Float {
        var r = dc.getWidth() / 2.0;
        var d = r - y;
        return Math.sqrt(r * r - d * d).toFloat();
    }

    //! fitTextToArea wraps with "\n"
    function split(text as String) as Array<String> {
        var lines = [] as Array<String>;
        var rest = text;
        var i = rest.find("\n");
        while (i != null) {
            lines.add(rest.substring(0, i) as String);
            rest = rest.substring(i + 1, rest.length()) as String;
            i = rest.find("\n");
        }
        lines.add(rest);
        return lines;
    }
}
