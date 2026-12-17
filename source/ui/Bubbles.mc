// SPDX-License-Identifier: Apache-2.0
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
//! "typing" dots, a grey note, the "new conversation" divider, the bezel scroll bar. Where they go on the
//! screen comes from the `Layout`; the bubbles' own sizes and colours are set on the fēnix 8 Solar 51 mm.
module Bubbles {

    const COMMAND_BUBBLE = 0x0055AA;
    const REPLY_BUBBLE = 0x555555;
    const REPLY_LINES = 2;     // lines shown of a reply taller than the conversation area

    // Wrapped lines by font and text: wrapping every bubble on every frame was too slow to follow a
    // finger dragging the conversation on the fēnix 8
    var _wrapped as Dictionary<String, Array<String>> = {} as Dictionary<String, Array<String>>;

    //! [kind, lines, right, fill, textColor]
    function textItem(layout as Layout, text as String, font as FontDefinition, right as Boolean, fill as Number,
            textColor as Number) as Array {
        var key = font.toString() + "|" + text;
        var lines = _wrapped[key];
        if (lines == null) {
            if (_wrapped.size() > 40) {
                _wrapped = {} as Dictionary<String, Array<String>>;
            }
            var wrapped = Graphics.fitTextToArea(text, font, layout.bubbleText, 10000, false);
            lines = split(wrapped != null ? wrapped : text);
            _wrapped[key] = lines;
        }
        return [ITEM_TEXT, lines, right, fill, textColor];
    }

    //! A grey line of text without a bubble (a command that got no reply)
    function noteItem(layout as Layout, text as String, font as FontDefinition) as Array {
        var item = textItem(layout, text, font, false, 0, Graphics.COLOR_LT_GRAY);
        item[0] = ITEM_NOTE;
        return item;
    }

    //! [kind, null, right, fill, pulse] - pulse: the three dots light up together instead of in turn
    function dotsItem(right as Boolean, fill as Number, pulse as Boolean) as Array {
        return [ITEM_DOTS, null, right, fill, pulse];
    }

    function dividerItem(text as String) as Array {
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
    function shownOf(layout as Layout, item as Array, area as Number) as Number {
        var lines = item[0] == ITEM_DOTS ? 0 : (item[1] as Array).size();
        return shownHeight(layout, item[0] as Number, lines, area);
    }

    //! The dots whole; a reply that fits the area (`area` px) whole, with the bubble's bottom padding and
    //! corners - the command above it moves up as far as that needs; a reply taller than the area its
    //! first REPLY_LINES lines under the top padding, the rest below the edge (the cut says: scroll on)
    function shownHeight(layout as Layout, kind as Number, lines as Number, area as Number) as Number {
        if (kind == ITEM_DOTS) {
            return layout.dotsHeight;
        }
        var lineHeight = layout.lineHeight;
        var pad = kind == ITEM_TEXT ? layout.bubblePad : 0;
        var whole = lines * lineHeight + 2 * pad;
        if (whole <= area) {
            return whole;
        }
        return REPLY_LINES * lineHeight + pad;
    }

    function itemHeight(layout as Layout, item as Array) as Number {
        if (item[0] == ITEM_DOTS) {
            return layout.dotsHeight;
        }
        var lines = (item[1] as Array).size() * layout.lineHeight;
        return item[0] == ITEM_TEXT ? lines + 2 * layout.bubblePad : lines;
    }

    //! Top-aligned while it fits (nothing jumps). When it does not fit, the latest command (item
    //! `anchor`) stands right under the line below the status and its reply below it - the reply
    //! arriving does not push the command out of sight; a command taller than the screen moves up until
    //! the first lines of its reply (or the dots) show (`startAt`). `scroll` is in lines
    //! from there: positive = back to earlier messages (UP), negative = further down a long reply
    //! (DOWN), in pixels. The scroller follows where the view starts (`Scroller.follow`) and gets the
    //! scroll clamped to what the conversation allows.
    function drawConversation(dc as Dc, layout as Layout, items as Array<Array>, font as FontDefinition,
            tick as Number, scroller as Scroller, anchor as Number) as Void {
        var top = layout.contentTop;
        var bottom = layout.talkBottom;
        var tops = [] as Array<Number>;
        var total = 0;
        for (var i = 0; i < items.size(); i++) {
            total += i > 0 ? layout.bubbleGap : 0;
            tops.add(total);
            total += itemHeight(layout, items[i]);
        }
        var area = bottom - top;
        var overflow = total > area ? (total - area).toNumber() : 0;
        var base = overflow;
        if (anchor >= 0 && anchor < tops.size()) {
            var next = anchor + 1 < items.size() ? anchor + 1 : -1;
            base = startAt(tops[anchor], next >= 0 ? tops[next] : -1,
                next >= 0 ? shownOf(layout, items[next], area) : 0, area);
        }
        if (base > overflow) {
            base = overflow;
        }
        scroller.follow(base);
        var scroll = scroller.scroll;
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
        dc.setClip(0, top, layout.width, area);
        for (var i = 0; i < items.size(); i++) {
            var y = top - offset + tops[i];
            var ih = itemHeight(layout, items[i]);
            if (y + ih > top && y < bottom) {
                drawItem(dc, layout, items[i], font, y, tick);
            }
        }
        dc.clearClip();
        if (overflow > 0) {
            drawScrollBar(dc, layout, total, area, offset);
        }
        scroller.limitTo(scroll);
    }

    function drawItem(dc as Dc, layout as Layout, item as Array, font as FontDefinition, y as Number,
            tick as Number) as Void {
        var kind = item[0];
        if (kind == ITEM_DOTS) {
            drawDotsBubble(dc, layout, y, item[2] as Boolean, item[3] as Number, tick, item[4] as Boolean);
        } else if (kind == ITEM_TEXT) {
            drawBubble(dc, layout, item[1] as Array<String>, font, y, item[2] as Boolean, item[3] as Number,
                item[4] as Number);
        } else {
            var lines = item[1] as Array<String>;
            var lineHeight = layout.lineHeight;
            dc.setColor(item[4] as Number, Graphics.COLOR_TRANSPARENT);
            for (var k = 0; k < lines.size(); k++) {
                dc.drawText(layout.centreX, y + k * lineHeight, font, lines[k], Graphics.TEXT_JUSTIFY_CENTER);
            }
            if (kind == ITEM_DIVIDER) {
                // A thin line on both sides of "new conversation"
                var tw = dc.getTextWidthInPixels(lines[0], font);
                var mid = y + lineHeight / 2;
                var cx = layout.centreX;
                dc.drawLine(layout.replyLeft, mid, cx - tw / 2 - layout.dividerGap, mid);
                dc.drawLine(cx + tw / 2 + layout.dividerGap, mid, layout.dividerRight, mid);
            }
        }
    }

    //! Where a bubble `width` wide starts: against its side, the reply left, the command right - the
    //! same at any height, so a bubble keeps its place as it scrolls (`Layout.clearTheEdge`)
    function bubbleLeft(layout as Layout, right as Boolean, width as Number) as Number {
        return right ? layout.commandRight - width : layout.replyLeft;
    }

    //! A rounded bubble around the lines, against the right (command) or the left (reply) side
    function drawBubble(dc as Dc, layout as Layout, lines as Array<String>, font as FontDefinition, top as Number,
            right as Boolean, fill as Number, textColor as Number) as Number {
        var lineHeight = layout.lineHeight;
        var pad = layout.bubblePad;
        var textWidth = 0;
        for (var i = 0; i < lines.size(); i++) {
            var lw = dc.getTextWidthInPixels(lines[i], font);
            if (lw > textWidth) {
                textWidth = lw;
            }
        }
        var bw = textWidth + 2 * pad;
        var bh = lines.size() * lineHeight + 2 * pad;
        var left = bubbleLeft(layout, right, bw);
        dc.setColor(fill, Graphics.COLOR_TRANSPARENT);
        dc.fillRoundedRectangle(left, top, bw, bh, layout.bubbleRadius);
        dc.setColor(textColor, Graphics.COLOR_TRANSPARENT);
        for (var i = 0; i < lines.size(); i++) {
            dc.drawText(left + pad, top + pad + i * lineHeight, font, lines[i], Graphics.TEXT_JUSTIFY_LEFT);
        }
        return bh.toNumber();
    }

    //! "Typing…": three dots lighting up in turn inside a small bubble where the text will appear
    function drawDotsBubble(dc as Dc, layout as Layout, top as Number, right as Boolean, fill as Number,
            tick as Number, pulse as Boolean) as Void {
        var width = layout.dotsWidth;
        var height = layout.dotsHeight;
        var left = bubbleLeft(layout, right, width);
        dc.setColor(fill, Graphics.COLOR_TRANSPARENT);
        dc.fillRoundedRectangle(left, top, width, height, layout.bubbleRadius);
        // Typing: one dot lit after another. Pulse: all three light and dim together, 800 ms
        // each (ticks of 100 ms; 500 ms looked hurried while listening); every dot the same size
        var active = (tick / 3) % 3;
        var lit = (tick / 8) % 2 == 0;
        for (var i = 0; i < 3; i++) {
            var on = pulse ? lit : i == active;
            dc.setColor(on ? Graphics.COLOR_WHITE : Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(left + width / 2 + (i - 1) * layout.dotsStep, top + height / 2,
                layout.dotRadius);
        }
    }

    //! Garmin-style scroll bar on the left bezel (the right side is the START hint)
    //! Where the visible part is, as a straight line - the watch's menus draw it so (a thin arc
    //! showed every stair step on this screen)
    function drawScrollBar(dc as Dc, layout as Layout, total as Number, area as Number, offset as Number) as Void {
        var shown = area.toFloat() / total;
        drawScrollLine(dc, layout, offset.toFloat() / total, shown);
    }

    //! A straight thin track with a thicker light thumb on it, left of the bubbles - as the
    //! watch's menus draw it: a straight line has no stair steps
    function drawScrollLine(dc as Dc, layout as Layout, at as Float, shown as Float) as Void {
        var x = layout.scrollX;
        var top = layout.scrollTop;
        var length = layout.scrollLength;
        dc.setColor(Graphics.COLOR_DK_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.fillRectangle(x, top, 1, length);
        var thumb = Layout.px(length * shown);
        if (thumb < 12) {
            thumb = 12;
        }
        var y = top + Layout.px((length - thumb) * (shown < 1 ? at / (1 - shown) : 0));
        // The thumb in white, as the START hint: what tells where you are and what to press stands out; the
        // track, the status and the lines stay grey - they only inform
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.fillRectangle(x - 1, y, 3, thumb);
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
