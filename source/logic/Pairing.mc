// SPDX-License-Identifier: Apache-2.0
import Toybox.Lang;
import Toybox.Timer;
import Toybox.WatchUi;

//! The pairing's notice while there is no code
enum PairNotice {
    PAIR_NOTICE_NONE,
    PAIR_NOTICE_NO_ADDRESS,     // no house address in the Connect IQ app
    PAIR_NOTICE_OPEN_IN_HA,     // open "Add watch" in Home Assistant
    PAIR_NOTICE_GAVE_UP,        // asked long enough: START starts again
    PAIR_NOTICE_ERROR           // a failed request, in plain words
}

//! Pairing with the house: the code to compare in Home Assistant, polling for the key. Runs only
//! while the app has no key; the conversation starts it and is told when the key is there.
class Pairing {

    const POLL_MS = 2000;
    const CLOSED_RETRY_MS = 5000;        // "Add watch" not open yet: ask again
    // Pairing asks the house this long at most (Home Assistant's window is 3 minutes; codes come
    // again while it is open), then stops with a note - START starts it again
    const CAP_MS = 600000;
    const KEY_MIN_LENGTH = 16;           // a key shorter than this is not one Home Assistant made
    const CONFIRM_TRIES = 3;             // the confirming ping, sent again when lost on the way

    //! The six digits to compare in Home Assistant; "" until Home Assistant gives them
    var code as String = "";
    //! What to do, while there is no code (no address, open "Add watch", a connection error): its kind -
    //! what the screen and the logic tell apart - and its text
    var noticeKind as PairNotice = PAIR_NOTICE_NONE;
    var notice as String = "";

    private var _client as HaClient;
    private var _onPaired as Method() as Void;
    private var _timer as Timer.Timer;
    private var _pairId as String = "";
    private var _active as Boolean = false;
    // The one request on its way (pair or poll): a second is not sent, a late answer of an abandoned
    // one is ignored
    private var _request as AnswerRequest?;
    private var _url as String = "";         // the address this pairing asks
    private var _since as Number = 0;        // 0: not started; then when this pairing began
    private var _confirmTries as Number = 0;
    // The confirming ping on its way: given up when the app closes (not when it goes away - Home Assistant
    // stores the watch only on it), so it is not sent again
    private var _confirmRequest as AnswerRequest?;
    // Paused while it went on (the background, or begun there): back on screen it goes on. One that gave up or
    // stopped on an error waits for START, under its note
    private var _resumeOnReturn as Boolean = false;
    //! The pairing stopped by itself - gave up, or an error asking again does not help: the note stays, the app
    //! has its idle time
    private var _onGaveUp as Method() as Void;

    //! timer: the conversation's wait timer - pairing and a command never wait at the same time,
    //! and watches limit how many timers may run
    function initialize(client as HaClient, timer as Timer.Timer, onPaired as Method() as Void,
            onGaveUp as Method() as Void) {
        _client = client;
        _timer = timer;
        _onPaired = onPaired;
        _onGaveUp = onGaveUp;
    }

    //! Also the retry while "Add watch" is not open yet: the hint stays on screen until Home
    //! Assistant answers something new (clearing it flashed the waiting dots every 5 s)
    function begin() as Void {
        // START, a resume, a settings change while a request is on its way to the same address:
        // its answer is awaited, not a second request sent
        if (_active && _request != null && Settings.houseUrl().equals(_url)) {
            return;
        }
        // Started anew - START, a resume, a restart for a new address - not asked again while it goes on (its
        // retry timer, a poll that found it over): a stale note goes only then
        var fresh = !_active;
        abandon();
        if (_since == 0) {
            _since = System.getTimer();
        } else if (System.getTimer() - _since > CAP_MS) {
            giveUp();
            return;
        }
        _active = true;
        _timer.stop();
        code = "";
        _pairId = "";
        _url = Settings.houseUrl();
        if (Settings.houseUrl().length() == 0) {
            // Nothing to ask without an address: stopped with the note, the app has its idle time; the address
            // set in the Connect IQ app starts it again (onSettingsChanged), as does START
            setNotice(PAIR_NOTICE_NO_ADDRESS, Settings.text(Rez.Strings.PairNoAddress));
            stopped();
            WatchUi.requestUpdate();
            return;
        }
        // A pairing kept from before (the app closed meanwhile): the same code, and its key if the
        // code was typed in Home Assistant meanwhile
        var kept = Settings.pairingInProgress();
        if (kept != null) {
            _pairId = kept[0];
            code = kept[1];
            clearNotice();
            poll();
            WatchUi.requestUpdate();
            return;
        }
        // What to do shows from the first moment - no passing "connecting" state that flashes by; "set the
        // address" is stale once there is one, so is "gave up" or an old error when it starts anew
        if (noticeKind == PAIR_NOTICE_NONE || noticeKind == PAIR_NOTICE_NO_ADDRESS
                || (fresh && (noticeKind == PAIR_NOTICE_GAVE_UP || noticeKind == PAIR_NOTICE_ERROR))) {
            setNotice(PAIR_NOTICE_OPEN_IN_HA, Settings.text(Rez.Strings.PairOpenInHa));
        }
        send(method(:onPair));
        _client.pair(Settings.watchInfo(), (_request as AnswerRequest).method(:onResult));
        WatchUi.requestUpdate();
    }

    //! For the tests only: when this pairing began (the cap is minutes, which a test cannot wait)
    function setSince(time as Number) as Void {
        _since = time;
    }

    //! The pairing goes on - asking the house - not paused, given up or stopped (an error, no address)
    function isActive() as Boolean {
        return _active;
    }

    //! The address this pairing asks ("" before it starts)
    function address() as String {
        return _url;
    }

    //! A new address while pairing: the pairing kept for the old one is dropped, a new one starts
    function restart() as Void {
        abandon();
        _active = false;
        Settings.clearPairingInProgress();
        begin();
    }

    private function send(callback as Method(result as Result) as Void) as Void {
        _request = new AnswerRequest(callback);
    }

    private function abandon() as Void {
        if (_request != null) {
            (_request as AnswerRequest).abandoned = true;
            _request = null;
        }
    }

    function setNotice(kind as PairNotice, text as String) as Void {
        noticeKind = kind;
        notice = text;
    }

    function clearNotice() as Void {
        setNotice(PAIR_NOTICE_NONE, "");
    }

    //! Stopped with its note - an error asking again does not help, or no address: START asks again; the app has
    //! its idle time like an idle app - it closes by itself
    private function stopped() as Void {
        stop();
        // The code goes - it is not polled any more; the note shows, and START asks again
        code = "";
        _pairId = "";
        _onGaveUp.invoke();
    }

    //! Asked long enough: stopped, with a note; START starts it again
    private function giveUp() as Void {
        stop();
        code = "";
        _pairId = "";
        setNotice(PAIR_NOTICE_GAVE_UP, Settings.text(Rez.Strings.PairGaveUp));
        _onGaveUp.invoke();
        WatchUi.requestUpdate();
    }

    //! The app went to the background: nothing asks the house until it is back (resume)
    function pause() as Void {
        _resumeOnReturn = _resumeOnReturn || _active;
        abandon();
        if (_confirmRequest != null) {
            (_confirmRequest as AnswerRequest).abandoned = true;
            _confirmRequest = null;
        }
        _active = false;
        _timer.stop();
    }

    //! Back from the background: the same pairing goes on (its id is kept on the watch) - only one that went on
    //! when the app went away, or began there
    function resume() as Void {
        if (!_resumeOnReturn) {
            return;
        }
        _resumeOnReturn = false;
        if (!_active) {
            begin();
        }
    }

    //! A pairing begun while the app is away starts when it is back
    function startOnReturn() as Void {
        _resumeOnReturn = true;
    }

    //! Back on screen it goes on (resume would start it)
    function resumesOnReturn() as Boolean {
        return _resumeOnReturn;
    }

    function stop() as Void {
        _resumeOnReturn = false;
        abandon();
        _active = false;
        _since = 0;
        _timer.stop();
    }

    function onPair(result as Result) as Void {
        _request = null;
        if (!_active) {
            return;
        }
        if (result.ok()) {
            _pairId = result.text("pair_id");
            code = result.text("code");
            clearNotice();
            Settings.setPairingInProgress(_pairId, code);
            _timer.start(method(:poll), POLL_MS, false);
        } else {
            if (result.kind == RESULT_PAIRING_CLOSED || result.kind == RESULT_BUSY) {
                setNotice(PAIR_NOTICE_OPEN_IN_HA, Settings.text(Rez.Strings.PairOpenInHa));
            } else {
                setNotice(PAIR_NOTICE_ERROR, Messages.describe(result));
            }
            // Not worth asking again when something is to be done elsewhere (an update, https):
            // the note says what, START asks again
            if (Messages.retryHelps(result)) {
                _timer.start(method(:begin), CLOSED_RETRY_MS, false);
            } else {
                stopped();
            }
        }
        WatchUi.requestUpdate();
    }

    function poll() as Void {
        if (!_active || _pairId.length() == 0 || _request != null) {
            return;
        }
        if (System.getTimer() - _since > CAP_MS) {
            giveUp();
            return;
        }
        send(method(:onPoll));
        _client.pollPairing(_pairId, (_request as AnswerRequest).method(:onResult));
    }

    function onPoll(result as Result) as Void {
        _request = null;
        if (!_active) {
            return;
        }
        var key = result.ok() ? result.text("key") : "";
        if (result.ok() && result.text("state").equals("paired") && key.length() < KEY_MIN_LENGTH) {
            // Not a key Home Assistant made: this pairing is useless - a new one starts
            Settings.clearPairingInProgress();
            begin();
        } else if (result.ok() && result.text("state").equals("paired")) {
            Settings.setKey(key);
            Settings.clearPairingInProgress();
            // The proof for Home Assistant: a request signed with the new key - it stores the watch
            // only then; sent again when lost on the way
            _confirmTries = 1;
            confirm();
            code = "";
            clearNotice();
            stop();
            _onPaired.invoke();
        } else if (!result.ok() && !Messages.retryHelps(result)) {
            setNotice(PAIR_NOTICE_ERROR, Messages.describe(result));
            stopped();
        } else if (result.ok() || !ended(result)) {
            // Pending, or the connection failed for a moment: the code stays on screen - Home
            // Assistant still shows it, and a key confirmed meanwhile can still be collected
            _timer.start(method(:poll), POLL_MS, false);
        } else {
            // Over (expired, closed): a kept pairing is gone too - a new one starts
            Settings.clearPairingInProgress();
            begin();
        }
        WatchUi.requestUpdate();
    }

    //! Home Assistant stores the watch once this arrives: lost on the way, it is sent again a few
    //! times; refused (401), the next command finds out and pairing starts again
    private function confirm() as Void {
        var request = new AnswerRequest(method(:onKeyConfirmed));
        _confirmRequest = request;
        _client.ping(request.method(:onResult));
    }

    function onKeyConfirmed(result as Result) as Void {
        _confirmRequest = null;
        if (!result.ok() && result.kind != RESULT_UNAUTHORIZED && _confirmTries < CONFIRM_TRIES) {
            _confirmTries++;
            confirm();
        }
    }

    //! Home Assistant answered that this pairing is over (expired, closed, refused)
    private function ended(result as Result) as Boolean {
        return result.kind == RESULT_EXPIRED || result.kind == RESULT_PAIRING_CLOSED
            || result.kind == RESULT_NOT_FOUND || result.kind == RESULT_TOO_MANY;
    }
}
