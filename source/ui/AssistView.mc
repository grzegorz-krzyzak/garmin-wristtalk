// SPDX-License-Identifier: Apache-2.0
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.System;
import Toybox.WatchUi;

enum NoticeIcon {
    NOTICE_ERROR,
    NOTICE_QUESTION,
    NOTICE_DONE,
    NOTICE_SPEAKER_OFF,
    NOTICE_CROSS,
    NOTICE_NO_ENTRY
}

//! Draws what the conversation holds; knows nothing about the network
class AssistView extends WatchUi.View {

    private var _c as Conversation;
    private var _scroller as Scroller;
    private var _layout as Layout;       // where everything goes on this watch's screen
    private var _startHint as BitmapResource;   // the watch's own START hint, loaded once
    private var _commandsSeen as Number = 0;
    private var _exitQuestion as WatchUi.Confirmation?;  // the "Exit?" put up last

    function initialize(conversation as Conversation, scroller as Scroller) {
        View.initialize();
        _layout = Layout.ofThisWatch();
        _startHint = WatchUi.loadResource(Rez.Drawables.StartHint) as BitmapResource;
        _c = conversation;
        _scroller = scroller;
        _c.onAskExit = method(:askExit);
        _c.exitQuestionGone = method(:exitQuestionGone);
    }

    //! Before closing on idle: the watch's own yes / no question, not a screen of ours - its marks,
    //! buttons and touch are the watch's, on every model
    function askExit() as Void {
        _exitQuestion = null;  // first: no earlier question stays recorded, whatever throws below
        var question = new WatchUi.Confirmation(_c.exitQuestion());
        WatchUi.pushView(question, new ExitDelegate(_c), WatchUi.SLIDE_IMMEDIATE);
        _exitQuestion = question;  // only one the watch took
    }

    //! The "Exit?" put up has gone back to what the app knows is under it: our menu, or the "Pair again?" over it
    //! (over the app's own view, onShow tells it). Anything else the watch says - another object, nothing, an
    //! error - counts as the question still up: the countdown closes the app, as the question says, rather than
    //! a mistaken "No" keeping it open. Only a question the watch took
    function exitQuestionGone() as Boolean {
        var question = _exitQuestion;
        if (question == null) {
            return false;
        }
        try {
            var top = WatchUi.getCurrentView()[0];
            if (top == null || top == question) {
                return false;
            }
            var pair = AppMenu.pairQuestion;
            return top instanceof WatchUi.Menu2 || (pair != null && top == pair);
        } catch (e) {
            return false;
        }
    }

    function onShow() as Void {
        // The menu's way in on a watch without hold UP: the watch's action menu bar (AssistDelegate)
        if (Capabilities.hasActionMenu()) {
            setActionMenuIndicator({:enabled => true});
        }
        _c.startOnce();
        _c.onUncovered();
        _c.onForeground();
        _c.onExitQuestionGone();
    }

    //! Hidden: by our menu (it marked itself), by the "Exit?" question, or by the system - the watch
    //! face, the app switcher
    function onHide() as Void {
        if (!_c.menuOpen() && !_c.askingExit()) {
            _c.onBackground();
        }
    }

    function onUpdate(dc as Dc) as Void {
        Capabilities.smoothEdges(dc);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();
        if (_c.state == STATE_PAIRING) {
            drawPairing(dc);
        } else {
            drawConversationScreen(dc);
        }
    }

    //! The pairing code to compare with Home Assistant, or what to do first
    private function drawPairing(dc as Dc) as Void {
        var l = _layout;
        var cx = l.centreX;
        var font = Graphics.FONT_XTINY;
        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, l.statusY, font, Settings.text(Rez.Strings.PairTitle), Graphics.TEXT_JUSTIFY_CENTER);
        drawHeaderLine(dc);
        var notice = _c.pairing.notice;
        var code = _c.pairing.code;
        if (code.length() == 6) {
            dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, l.pairCodeY, Graphics.FONT_NUMBER_MEDIUM, code.substring(0, 3) + " " + code.substring(3, 6),
                Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
            drawLines(dc, Settings.text(Rez.Strings.PairConfirmInHa), font, l.pairConfirmY, Graphics.COLOR_LT_GRAY);
        } else if (_c.pairing.noticeKind == PAIR_NOTICE_OPEN_IN_HA) {
            // A short main line and a smaller hint where to find it, like pairing a TV
            var main = Graphics.fitTextToArea(notice, Graphics.FONT_TINY, l.textWide, l.noticeTall, true);
            if (main != null) {
                dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
                dc.drawText(cx, l.pairOpenY, Graphics.FONT_TINY, main, Graphics.TEXT_JUSTIFY_CENTER);
            }
            // Where, then the button as Home Assistant draws it: "+ Add watch" in a rounded frame
            dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, l.pairOpenHintY, font, Settings.text(Rez.Strings.PairOpenInHaHint), Graphics.TEXT_JUSTIFY_CENTER);
            drawButton(dc, Settings.text(Rez.Strings.PairAddWatchButton), font, l.pairOpenHintY + l.lineHeight + l.buttonGap);
        } else if (notice.length() > 0) {
            drawLines(dc, notice, font, l.pairNoticeY, Graphics.COLOR_WHITE);
        }
    }

    //! The thin line under the header (the status or a title). Every screen with a header has it.
    private function drawHeaderLine(dc as Dc) as Void {
        var l = _layout;
        dc.setColor(Graphics.COLOR_DK_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawLine(l.centreX - l.headerLineHalf, l.headerLineY, l.centreX + l.headerLineHalf, l.headerLineY);
    }

    //! A text on a filled button, centred, its top at `top`. Filled blue like the command bubbles: a thin
    //! ring (outline) shows every stair step on this screen (no anti-aliasing), a filled shape
    //! with the bubbles' radius does not
    private function drawButton(dc as Dc, text as String, font as FontDefinition, top as Number) as Void {
        var bw = dc.getTextWidthInPixels(text, font) + 2 * _layout.buttonPadX;
        var bh = _layout.lineHeight + 2 * _layout.buttonPadY;
        dc.setColor(Bubbles.COMMAND_BUBBLE, Graphics.COLOR_TRANSPARENT);
        dc.fillRoundedRectangle(_layout.centreX - bw / 2, top, bw, bh, _layout.bubbleRadius);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(_layout.centreX, top + bh / 2, font, text, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    //! Wrapped, centred lines. Colours across the screens: what matters in white, what helps
    //! (hints, the status) in grey
    private function drawLines(dc as Dc, text as String, font as FontDefinition, top as Number,
            color as Number) as Void {
        var fitted = Graphics.fitTextToArea(text, font, _layout.textWide, _layout.textTall, true);
        if (fitted != null) {
            dc.setColor(color, Graphics.COLOR_TRANSPARENT);
            dc.drawText(_layout.centreX, top, font, fitted, Graphics.TEXT_JUSTIFY_CENTER);
        }
    }

    private function drawConversationScreen(dc as Dc) as Void {
        var l = _layout;
        var c = _c;
        // The status line stays quiet: one grey for every state, colour only for an error; the
        // bubbles below carry the colour
        var status = "";
        var color = Graphics.COLOR_LT_GRAY;
        var hint = true;
        // What the screen shows of the state (ShownState): a waiting state without its look yet
        // shows its content only - "Recognising" not yet shown still looks like listening
        var s = c.shown.state;
        var revealed = c.shown.revealed;
        if (s == STATE_RECOGNIZING && !revealed) {
            s = STATE_LISTENING;
            revealed = true;
        }
        if (s == STATE_CONNECTING) {
            status = revealed ? Settings.text(Rez.Strings.StatusConnecting) : "";
            hint = false;
        } else if (s == STATE_RECOGNIZING) {
            status = Settings.text(Rez.Strings.StatusRecognizing);
            hint = false;
        } else if (s == STATE_SENDING) {
            status = revealed ? Settings.text(Rez.Strings.StatusThinking) : "";
            hint = false;
        } else if (s == STATE_LOADING_VOICE) {
            status = revealed ? Settings.text(Rez.Strings.StatusLoadingVoice) : "";
        } else if (s == STATE_PLAYING) {
            status = Settings.text(Rez.Strings.StatusReplying);
        } else if (s == STATE_ERROR) {
            status = Settings.text(Rez.Strings.StatusError);
            color = Graphics.COLOR_ORANGE;
            hint = c.canRetry;  // to be fixed elsewhere: START does nothing
        }
        // While listening the watch shows its own microphone in the middle of the top: it is the
        // recording light, so there is no status
        if (status.length() > 0) {
            dc.setColor(color, Graphics.COLOR_TRANSPARENT);
            dc.drawText(l.centreX, l.statusY, Graphics.FONT_XTINY, status, Graphics.TEXT_JUSTIFY_CENTER);
        }
        // The reply mode, always at one place: in the middle above the status line (and above the
        // watch's own microphone while listening); hold UP switches it
        if (Capabilities.hasSpeaker()) {
            drawSpeaker(dc, l.centreX, l.iconY, Settings.textOnly(), l.iconScale, Graphics.COLOR_LT_GRAY);
        }
        // The START arc: blinking while the app waits for START (Conversation.pulseOn), steady where
        // START may be pressed, none where it does nothing. An empty idle screen also says what to do.
        var empty = s == STATE_IDLE && c.isEmpty();
        var blinkedOff = c.waitingForStart() && c.pulsing && !c.pulseOn;
        if (hint && !blinkedOff) {
            drawStartHint(dc);
        }
        if (empty && c.popup.length() == 0) {
            drawLines(dc, Settings.text(Rez.Strings.PressStartToSpeak), Graphics.FONT_XTINY, l.pressStartY,
                Graphics.COLOR_WHITE);
        }

        // XTINY: TINY fits only three lines of a reply on this screen and cut the last bubble
        var font = Graphics.FONT_XTINY;
        var items = [] as Array<Array>;
        var anchor = -1;  // the latest command - it stays at the top of the conversation area
        for (var i = 0; i < c.history.size(); i++) {
            var entry = c.history[i];
            if (entry.kind == ENTRY_DIVIDER) {
                items.add(Bubbles.dividerItem(Settings.text(Rez.Strings.NewConversation)));
                continue;
            }
            anchor = items.size();
            items.add(Bubbles.textItem(l, entry.command, font, true, Bubbles.COMMAND_BUBBLE, Graphics.COLOR_WHITE));
            if (entry.failed) {
                // A command that failed: a short grey note, the error itself is gone with its moment
                items.add(Bubbles.noteItem(l, Settings.text(Rez.Strings.NoReply), font));
            } else if (entry.empty) {
                items.add(Bubbles.noteItem(l, Settings.text(Rez.Strings.ReplyEmpty), font));
            } else if (entry.reply.length() > 0) {
                items.add(Bubbles.textItem(l, entry.reply, font, false, Bubbles.REPLY_BUBBLE,
                    Graphics.COLOR_WHITE));
            }
        }
        var taking = s == STATE_LISTENING || s == STATE_RECOGNIZING;
        if (c.heard.length() > 0 && !taking) {
            anchor = items.size();
            items.add(Bubbles.textItem(l, c.heard, font, true, Bubbles.COMMAND_BUBBLE, Graphics.COLOR_WHITE));
        } else if (taking) {
            // Blue dots where the command will appear. Listening: the three pulse together - the
            // voice coming in; recognising: they light up in turn, as the grey dots of the agent
            // answering - a result being worked out (the two states must not look the same)
            anchor = items.size();
            items.add(Bubbles.dotsItem(true, Bubbles.COMMAND_BUBBLE, s == STATE_LISTENING));
        }
        if (s == STATE_SENDING) {
            // The reply waits for "Thinking" to have stayed its minimum
            if (revealed) {
                items.add(Bubbles.dotsItem(false, Bubbles.REPLY_BUBBLE, false));
            }
        } else if (c.reply.length() > 0 && s != STATE_ERROR && !taking) {
            items.add(Bubbles.textItem(l, c.reply, font, false, Bubbles.REPLY_BUBBLE, Graphics.COLOR_WHITE));
        } else if (c.answeredEmpty && s != STATE_ERROR && !taking) {
            // Went through, the agent said nothing
            items.add(Bubbles.noteItem(l, Settings.text(Rez.Strings.ReplyEmpty), font));
        }
        // Bubbles scroll under the line
        drawHeaderLine(dc);
        // An error: like a system screen in the middle, not a reply bubble (orange on grey read
        // pink on purple on this screen, and it looked as if the assistant said it)
        if (s == STATE_ERROR) {
            drawNotice(dc, NOTICE_ERROR, c.error, c.errorHint);
            return;
        }
        // A popup the same way, in place of the bubbles - not a framed box over them; once the
        // screen has caught up with the state (it follows a waiting look's minimum too)
        if (c.popup.length() > 0 && c.shown.settled()) {
            var kind = c.popupKind;
            drawNotice(dc,
                // BACK that did not stop the command (it runs): "!"; whether it did is not known: "?"
                kind == POPUP_PAIRED ? NOTICE_DONE
                    : kind == POPUP_COMMAND_SENT || kind == POPUP_TOO_LATE ? NOTICE_ERROR
                    : kind == POPUP_NOT_HEARD || kind == POPUP_NOT_CONFIRMED ? NOTICE_QUESTION
                    : kind == POPUP_CANCELLING || kind == POPUP_CANCELLED ? NOTICE_CROSS
                    : kind == POPUP_STOPPED ? NOTICE_NO_ENTRY
                    : NOTICE_SPEAKER_OFF, // POPUP_VOICE_FAILED
                c.popup, kind == POPUP_NOT_HEARD ? Settings.text(Rez.Strings.NotHeardHint) : "");
            return;
        }
        // A new command: back to it
        if (c.commandCount != _commandsSeen) {
            _commandsSeen = c.commandCount;
            _scroller.reset();
        }
        _scroller.lineHeight = l.lineHeight;
        _scroller.advance(System.getTimer());
        Bubbles.drawConversation(dc, l, items, font, c.tick, _scroller, anchor);
        if (_scroller.gliding()) {
            WatchUi.requestUpdate();
        }
    }

    //! The error screen and the popups, one layout in place of the bubbles: a white mark, the message
    //! in white, what to do below it in grey - the block as a whole in the middle of the area under the
    //! header line
    private function drawNotice(dc as Dc, icon as NoticeIcon, message as String, hint as String) as Void {
        var l = _layout;
        var cx = l.centreX;
        var font = Graphics.FONT_XTINY;
        var r = l.markRadius;
        var text = Graphics.fitTextToArea(message, font, l.noticeWide, l.noticeTall, true);
        var small = hint.length() > 0 ? Graphics.fitTextToArea(hint, font, l.noticeHintWide, l.noticeTall, true) : null;
        var textLines = text != null ? Bubbles.split(text).size() : 0;
        var smallLines = small != null ? Bubbles.split(small).size() : 0;
        var block = 2 * r + l.markGap;
        if (text != null) {
            block += textLines * l.lineHeight;
        }
        if (small != null) {
            block += l.hintGap + smallLines * l.lineHeight;
        }
        // The block's top: whole pixels, so its centre is the area's (to half a pixel)
        var y = l.contentTop + (l.contentBottom - l.contentTop - block) / 2;
        drawMark(dc, cx, y + r, icon);
        y += 2 * r + l.markGap;
        if (text != null) {
            dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, y, font, text, Graphics.TEXT_JUSTIFY_CENTER);
            y += textLines * l.lineHeight + l.hintGap;
        }
        if (small != null) {
            dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, y, font, small, Graphics.TEXT_JUSTIFY_CENTER);
        }
    }

    //! A notice's mark, white (what matters on every screen; the colour stays in the status line):
    //! one ring for every mark - "!", "?", stop, cancelled, done - with its sign drawn inside to the
    //! ring's size. The speaker has no ring: it is the reply mode's icon, the same as in the status line.
    private function drawMark(dc as Dc, cx as Number, cy as Number, icon as NoticeIcon) as Void {
        var r = _layout.markRadius;
        if (icon == NOTICE_SPEAKER_OFF) {
            // The status line's speaker (scale 1), crossed out, at the ring's size
            drawSpeaker(dc, cx, cy, true, r * 0.145, Graphics.COLOR_WHITE);
            return;
        }
        var pen = _layout.markPen;
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(pen);
        dc.drawCircle(cx, cy, r);
        if (icon == NOTICE_ERROR || icon == NOTICE_QUESTION) {
            dc.drawText(cx, cy, Graphics.FONT_XTINY, icon == NOTICE_ERROR ? "!" : "?",
                Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        } else if (icon == NOTICE_DONE) {
            // A tick, its corner a little left of and below the centre - it looks centred so
            var side = Layout.px(r * 0.45);
            var cornerX = cx - Layout.px(r * 0.12);
            var cornerY = cy + Layout.px(r * 0.33);
            dc.drawLine(cx - side, cy, cornerX, cornerY);
            dc.drawLine(cornerX, cornerY, cx + side, cy - Layout.px(r * 0.3));
        } else if (icon == NOTICE_CROSS) {
            var d = Layout.px(r * 0.35);
            dc.drawLine(cx - d, cy - d, cx + d, cy + d);
            dc.drawLine(cx - d, cy + d, cx + d, cy - d);
        } else {
            // No entry: a bar across - stop; an odd height and width, so the centre row and column are its own
            var half = Layout.px(r * 0.6);
            dc.fillRectangle(cx - half, cy - pen + 1, 2 * half + 1, 2 * pen - 1);
        }
        dc.setPenWidth(1);
    }

    //! A small grey speaker; with a slash for "text only", with a sound wave otherwise
    //! `scale` 1 in the status line, the mark's size on a popup
    private function drawSpeaker(dc as Dc, x as Number, y as Number, muted as Boolean, scale as Numeric,
            color as Number) as Void {
        var k = scale;
        // Its points in whole pixels from a whole centre (`Layout.px`), at any scale
        var p1 = Layout.px(k);
        var p2 = Layout.px(2 * k);
        var p3 = Layout.px(3 * k);
        var p5 = Layout.px(5 * k);
        var p6 = Layout.px(6 * k);
        var p7 = Layout.px(7 * k);
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.fillRectangle(x - p6, y - p2, p3, p5);
        dc.fillPolygon([[x - p3, y - p2], [x + p1, y - p6], [x + p1, y + p7], [x - p3, y + p3]]);
        dc.setPenWidth(p2);
        if (muted) {
            dc.drawLine(x - p7, y + p6, x + p7, y - p6);
        } else {
            dc.drawArc(x + p1, y, p5, Graphics.ARC_COUNTER_CLOCKWISE, -40, 40);
        }
        dc.setPenWidth(1);
    }

    //! The hint by the START button: the watch's own (Garmin's Personality Library), white as the watch
    //! draws it in its own apps - its shape, size and place for each watch come with the build (an arc on
    //! the fēnix family, a bar on the Venu X1)
    private function drawStartHint(dc as Dc) as Void {
        dc.drawBitmap(_layout.hintX, _layout.hintY, _startHint);
    }
}

//! The answer to "Exit?" - yes closes the app, no keeps it
class ExitDelegate extends WatchUi.ConfirmationDelegate {

    private var _c as Conversation;

    function initialize(conversation as Conversation) {
        ConfirmationDelegate.initialize();
        _c = conversation;
    }

    function onResponse(response as WatchUi.Confirm) as Boolean {
        _c.answerExit(response == WatchUi.CONFIRM_YES);
        return true;
    }
}
