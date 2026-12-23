// SPDX-License-Identifier: Apache-2.0
import Toybox.Lang;
import Toybox.System;
import Toybox.WatchUi;

class AssistDelegate extends WatchUi.BehaviorDelegate {

    private var _conversation as Conversation;
    private var _scroller as Scroller;

    function initialize(conversation as Conversation, scroller as Scroller) {
        BehaviorDelegate.initialize();
        _conversation = conversation;
        _scroller = scroller;
    }

    // The presses, stamped: a select right after START's own press is START, any other select is a tap
    // on the screen (the fēnix 8 turns both into the same select; onKey never gets START - key 4,
    // KEY_ENTER - only onKeyPressed does). A page right after any press is UP / DOWN, else a swipe.
    private var _keyAt as Number = -10000;
    private var _startAt as Number = -10000;
    const SWIPE_LINES = 4;

    function onKeyPressed(keyEvent as WatchUi.KeyEvent) as Boolean {
        var now = System.getTimer();
        _keyAt = now;
        if (Input.isStart(keyEvent.getKey())) {
            _startAt = now;
        }
        return false;
    }

    private function fromButton() as Boolean {
        return Input.fromPress(_keyAt, System.getTimer());
    }

    //! START, or a tap: only START starts a command - touching the dimmed screen to wake it, or a tap
    //! right after UP / DOWN, does nothing
    function onSelect() as Boolean {
        if (Input.fromPress(_startAt, System.getTimer())) {
            _startAt = -10000;  // one press, one START: a tap or a palm right after it is not another
            _conversation.onSelect();
        }
        return true;
    }

    //! BACK cancels the current step; on the idle screen the default closes the app
    function onBack() as Boolean {
        return _conversation.onBack();
    }

    //! Hold UP: the menu - "Text only", the reply volume and "Pair again" (the Garmin way: hold UP = menu)
    function onMenu() as Boolean {
        openMenu();
        return true;
    }

    //! The watch's action menu bar swiped (Venu 4 and the other watches without hold UP): the same menu
    function onActionMenu() as Boolean {
        openMenu();
        return true;
    }

    private function openMenu() as Void {
        // Marked before it shows: the hide that follows is the menu's, not the system's
        _conversation.onCovered();
        WatchUi.pushView(AppMenu.build(_conversation), new AppMenuDelegate(_conversation), WatchUi.SLIDE_UP);
    }

    // A drag: the conversation follows the finger and glides after it (as the system lists do)
    private var _dragY as Number = 0;
    private var _dragAt as Number = 0;
    private var _dragV as Float = 0.0;
    private var _draggedAt as Number = -10000;

    function onDrag(dragEvent as WatchUi.DragEvent) as Boolean {
        var y = dragEvent.getCoordinates()[1];
        var now = System.getTimer();
        var type = dragEvent.getType();
        if (type == WatchUi.DRAG_TYPE_START) {
            _scroller.stop();
        } else if (type == WatchUi.DRAG_TYPE_CONTINUE) {
            var dy = y - _dragY;
            var dt = now - _dragAt;
            if (dt > 0) {
                _dragV = 0.6 * _dragV + 0.4 * (dy * 1000.0 / dt);
            }
            if (!_conversation.onScrollInput()) {
                _scroller.drag(dy);
            }
        } else {
            _scroller.glide(_dragV);
            _dragV = 0.0;
        }
        _dragY = y;
        _dragAt = now;
        _draggedAt = now;
        return true;
    }

    private function dragged() as Boolean {
        return System.getTimer() - _draggedAt < 600;
    }

    //! DOWN / UP scroll a line; a swipe (the same event, without a key pressed) half a screen -
    //! one line per swipe felt stiff on the fēnix 8
    function onNextPage() as Boolean {
        scrollLines(fromButton() ? 1 : SWIPE_LINES);
        return true;
    }

    function onPreviousPage() as Boolean {
        scrollLines(fromButton() ? -1 : -SWIPE_LINES);
        return true;
    }

    //! DOWN further into a long reply, UP back to earlier messages; a swipe right after a drag is
    //! the same finger - the drag has scrolled already
    private function scrollLines(count as Number) as Void {
        if (!dragged() && !_conversation.onScrollInput()) {
            _scroller.lines(count);
        }
    }
}
