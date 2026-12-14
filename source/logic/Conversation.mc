// SPDX-License-Identifier: Apache-2.0
import Toybox.Lang;
import Toybox.Math;
import Toybox.System;
import Toybox.Timer;
import Toybox.WatchUi;

enum State {
    STATE_PAIRING,      // no key: showing the pairing code, or waiting for "Add watch" in HA
    STATE_CONNECTING,   // the key is checked before the microphone opens
    STATE_IDLE,
    STATE_LISTENING,
    STATE_RECOGNIZING,
    STATE_SENDING,
    STATE_LOADING_VOICE,  // the reply text is on screen, its voice is on the way (a stall too)
    STATE_PLAYING,
    STATE_ERROR
}

//! What a popup says - the view picks its icon
enum PopupKind {
    POPUP_PAIRED,
    POPUP_VOICE,
    POPUP_TEXT_ONLY,
    POPUP_NOT_HEARD,
    POPUP_VOICE_FAILED, // the voice did not arrive, or was cut off - the text is there
    POPUP_COMMAND_SENT, // BACK after the command reached Home Assistant: it runs anyway
    POPUP_CANCELLING,   // BACK while listening: the cancel is on its way
    POPUP_CANCELLED,    // ... Home Assistant stopped the command before the agent
    POPUP_TOO_LATE,     // ... the agent has it: it runs, its reply follows
    POPUP_NOT_CONFIRMED, // ... no confirmation in time: it may run
    POPUP_STOPPED       // BACK while the voice loads or plays
}

enum EntryKind {
    ENTRY_EXCHANGE,
    ENTRY_DIVIDER       // "new conversation": Home Assistant forgot the earlier one (5 min)
}

//! One earlier entry of the conversation on screen: a command and its reply - or, when it failed, no
//! reply (the error is gone with its moment) - or the "new conversation" line
class HistoryEntry {

    var kind as EntryKind;
    var command as String;
    var reply as String;
    var failed as Boolean;
    var empty as Boolean = false;   // went through, the agent said nothing: "Done" under it

    function initialize(kind as EntryKind, command as String, reply as String, failed as Boolean) {
        self.kind = kind;
        self.command = command;
        self.reply = reply;
        self.failed = failed;
    }

    static function exchange(command as String, reply as String, failed as Boolean) as HistoryEntry {
        return new HistoryEntry(ENTRY_EXCHANGE, command, reply, failed);
    }

    static function divider() as HistoryEntry {
        return new HistoryEntry(ENTRY_DIVIDER, "", "", false);
    }
}

//! The logic of the app: states, the conversation on screen, settings, timers, decisions. It knows
//! neither the screen nor how a request travels - the client, recorder and player are passed in,
//! so the tests can use fakes.
class Conversation {

    const KEY_REREAD_MS = 300;           // no key at the start: read once more before pairing (shorter
                                         // than ShownState.SHOW_MS: "Connecting…" must not show meanwhile)
    const CONNECTING_CAP_MS = 10500;     // no answer: a connection error
    const NO_SPEECH_MS = 12000;          // from the first audio: nothing said -> "nothing heard"; 5 s was
                                         // too short through the phone (speech reached HA after 5-7 s)
    const LISTEN_CAP_MS = 20000;         // the end of a command that has no silence (noise): "final" here is the
                                         // integration's sign the watch still wants it run (it waits for it after its own 20 s)
    // From the end of listening to the reply text at most this long, whatever the house answers on
    // the way ("listening", "waiting" reset NO_ANSWER_MS, not this)
    const ANSWER_CAP_MS = 60000;
    // "listening" to the empty "final" (the text not there yet): asked again after a moment, at most
    // this many times
    const FINAL_AGAIN_MS = 300;
    const FINALS_AGAIN = 10;
    const REST_WAIT_MS = 1500;           // after START: the microphone's last audio, then "final"
    const CHUNK_TRIES = 3;               // a chunk lost on the way is sent again; after 3 tries an error
    const CHUNK_ANSWER_MS = 10000;       // no answer by then: counted as lost (the phone path can keep
                                         // a request without an answer)
    const CHUNKS_IN_FLIGHT = 2;          // through the phone one chunk takes 1.5-3.5 s: the next one
                                         // goes meanwhile (the integration takes them in any order)
    const CONVERSATION_TIMEOUT_MS = 300000;  // Home Assistant's chat session: 5 minutes
    const HISTORY_SIZE = 6;
    const TICK_MS = 100;
    const PULSE_MS = 800;                // the START arc blinking while the app waits for START: on
                                         // 800 ms, off 800 ms (the breathing width was hard to see)
    const POPUP_MS = 1500;               // a confirmation; a problem stays until START or BACK
    const NO_ANSWER_MS = 15000;          // "Recognising" / "Thinking" with no answer from the house this
                                         // long: an error, not a wait without end. Home Assistant answers
                                         // every request within 4 s, the phone adds up to 3.5 s. Seen on
                                         // the fēnix 8: requests reached the house, the answers never
                                         // came back, the app stayed in "Recognising"; reopening the
                                         // app helped
    const VOICE_POPUP_MS = 2000;         // the voice failed: a note over the reply, then the reply
    // BACK's cancel: no answer by then - "not confirmed". Measured: confirmed in 0.3-2.1 s (20 tries, Wi-Fi and
    // 5G); the longest rounded up to a second, plus one
    static const CANCEL_CONFIRM_MS = 4000;
    static const CANCEL_RETRY_MS = 500;         // a cancel failing at once is sent again after this

    var state as State = STATE_IDLE;
    var heard as String = "";
    var reply as String = "";
    var error as String = "";
    //! Under the error, what to do: START to try again, the app closing, or "" (the message says it)
    var errorHint as String = "";
    //! The error on screen goes away with another try (START); false: something is to be done
    //! elsewhere, so START does nothing and has no arc
    var canRetry as Boolean = true;
    var popup as String = "";
    var popupKind as PopupKind = POPUP_PAIRED;
    //! What the screen shows of `state` - waiting states without flashing by (ShownState)
    var shown as ShownState = new ShownState();
    //! Idle with nothing in the conversation: the START arc pulses (ticks every PULSE_MS)
    var pulsing as Boolean = false;
    //! The view's way to put up the "Exit?" question (the watch's own yes / no)
    var onAskExit as Method() as Void or Null = null;
    private var _askingExit as Boolean = false;
    //! The view: the "Exit?" it put up is no longer on top (BACK closes the watch's question with no answer)
    var exitQuestionGone as (Method() as Boolean) or Null = null;
    //! "Keep listening" after a failed voice: the microphone opens once its note has been shown
    private var _listenAfterNote as Boolean = false;
    //! While pulsing: the START arc on (true) or off. Switched by the clock every PULSE_MS, not by
    //! counting ticks - the fast ticks (a popup, the screen catching up) may come in between
    var pulseOn as Boolean = true;
    var tick as Number = 0;
    //! Counts the commands begun (and a cleared conversation): the view scrolls back to the latest
    var commandCount as Number = 0;
    //! The command went through and the agent said nothing (an empty reply): "Done" under it
    var answeredEmpty as Boolean = false;
    //! Earlier entries, oldest first
    var history as Array<HistoryEntry> = [] as Array<HistoryEntry>;

    private var _client as HaClient;
    private var _recorder as Recorder;
    private var _player as Player;
    private var _started as Boolean = false;
    private var _idleWhenShown as Boolean = false;  // the idle time was stopped by the menu
    private var _covered as Boolean = false;        // the menu (or its YES / NO) is on top
    private var _inBackground as Boolean = false;   // the system took the app away (watch face)
    private var _lastCommandAt as Number?;
    // The current command
    private var _session as String = "";
    // The command's audio on its way (what went, what is in flight); "final" is decided here
    private var _upload as Upload;
    private var _finalPending as Boolean = false;
    // Home Assistant said "recognizing": the command has ended there, more audio is not sent
    private var _inputEnded as Boolean = false;
    //! After START until the microphone has handed over all it holds (up to a second of speech)
    private var _awaitingRest as Boolean = false;
    private var _speech as Boolean = false;
    private var _textOnly as Boolean = false;
    private var _fastTicks as Boolean = false;
    private var _voice as Voice?;
    // The open reply poll and ping - abandoned when their command or key is given up
    private var _replyRequest as AnswerRequest?;
    // The empty start of the command: given up with it, so a timeout does not send it again after BACK
    private var _startRequest as AnswerRequest?;
    // The cancel of a command (BACK while listening or recognising) until its answer or CANCEL_CONFIRM_MS
    private var _cancel as Cancel;
    private var _pingRequest as AnswerRequest?;
    private var _answeredAt as Number = 0;   // the house's last answer in this command
    private var _listenUntil as Number = 0;  // listening ends by itself then
    private var _answerUntil as Number = 0;  // 0: listening; then the reply text is due by then
    private var _finalsAgain as Number = 0;
    private var _noAnswers as Number = 0;    // NO_ANSWER_MS errors in a row
    private var _pingResult as Result?;
    // Timers (watches limit how many may run): one for ticks and the popup, one for waits (pairing
    // shares it), one for closing on idle
    private var _tickTimer as Timer.Timer = new Timer.Timer();
    private var _waitTimer as Timer.Timer = new Timer.Timer();
    private var _animating as Boolean = false;
    private var _ticking as Boolean = false;
    private var _popupUntil as Number = 0;   // 0 = stays until dismissed
    private var _pulseAt as Number = 0;      // when pulseOn last switched

    var pairing as Pairing;
    var idle as IdleClose;

    function initialize(client as HaClient, recorder as Recorder, player as Player) {
        _client = client;
        _recorder = recorder;
        _player = player;
        pairing = new Pairing(client, _waitTimer, method(:onPaired), method(:onPairingGaveUp));
        idle = new IdleClose(method(:onIdleWarning));
        idle.onTick = method(:onCountdownTick);
        _cancel = new Cancel(client, CANCEL_CONFIRM_MS, CANCEL_RETRY_MS, method(:onCancelAnswer));
        _upload = new Upload(client, CHUNKS_IN_FLIGHT, CHUNK_TRIES, CHUNK_ANSWER_MS, method(:onChunk));
        Deferred.wake = method(:onDeferred);
    }

    //! A request's answer waits for a tick (net/Deferred)
    function onDeferred() as Void {
        runTicks();
    }

    // --- app lifecycle ------------------------------------------------------------------------

    //! Once, when the view shows: pair, or check the key and listen. The microphone opens only
    //! after Home Assistant has accepted the key - a removed watch goes straight to pairing instead
    //! of flashing "Listening"
    function startOnce() as Void {
        if (_started) {
            return;
        }
        _started = true;
        Settings.dropShortIdle();
        if (Settings.key() == null) {
            // A paired watch once opened on pairing with its key still stored: the key
            // is read once more after a moment; nothing shows meanwhile
            setState(STATE_CONNECTING, SHOW_WAITING);
            waitThen(KEY_REREAD_MS, method(:onKeyReread));
            return;
        }
        startWithKey();
    }

    //! The second read of the key at the start: still none - pairing
    function onKeyReread() as Void {
        if (state != STATE_CONNECTING) {
            return;
        }
        if (Settings.key() == null) {
            beginPairing();
        } else {
            startWithKey();
        }
    }

    private function startWithKey() as Void {
        if (Settings.listenOnOpen()) {
            setState(STATE_CONNECTING, SHOW_WAITING);
            _pingResult = null;
            waitThen(CONNECTING_CAP_MS, method(:onConnectingTimeout));
        } else {
            setState(STATE_IDLE, SHOW_AFTER_HOLD);
            armIdleExit(Settings.idleExitMs());
        }
        abandon(_pingRequest);
        var ping = new AnswerRequest(method(:onPing));
        _pingRequest = ping;
        _client.ping(ping.method(:onResult));
    }

    function onPing(result as Result) as Void {
        _pingRequest = null;
        if (state != STATE_CONNECTING) {
            // The check in the background (not listening on open), or one that came too late
            if (result.kind == RESULT_UNAUTHORIZED) {
                reconnect();
            }
            return;
        }
        _pingResult = result;
        // "Connecting…" on screen stays its minimum: the microphone opens when "Listening" shows
        var left = shown.holdLeft(System.getTimer());
        if (left > 0) {
            waitThen(left, method(:onConnected));
        } else {
            onConnected();
        }
    }

    function onConnectingTimeout() as Void {
        if (state == STATE_CONNECTING) {
            fail(Messages.describe(new Result(RESULT_TIMEOUT, 0, null)), true);
        }
    }

    function onConnected() as Void {
        var result = _pingResult;
        if (state != STATE_CONNECTING || result == null) {
            return;
        }
        _waitTimer.stop();
        if (result.ok()) {
            listen();
        } else {
            failRequest(result);
        }
    }

    //! Settings changed in the Connect IQ app: a new address (the key belongs to the old one). While
    //! pairing without a code yet (no address, "Add watch" not open) it starts again with the new
    //! settings - before, the address asked for stayed on screen until START, which nothing showed
    function onSettingsChanged() as Void {
        if (Settings.key() == null && state != STATE_PAIRING) {
            reconnect();
        } else if (state == STATE_PAIRING && !_inBackground) {
            if (!Settings.houseUrl().equals(pairing.address())) {
                // A new address drops the pairing (and the code) kept for the old one
                pairing.restart();
            } else if (pairing.code.length() == 0) {
                pairing.begin();
            }
            // Pairing goes on on screen again: no idle time - only when it did start, and not under "Exit?", whose
            // countdown goes on
            if (pairing.isActive() && !_askingExit) {
                stopIdle();
            }
        }
        WatchUi.requestUpdate();
    }

    function shutdown() as Void {
        // START was pressed and "final" waits for the microphone's rest: it goes now, with what is here - START
        // runs the command (rule 8: START's own "final", not one from the exit); without it the integration's
        // layer 2 would cancel the command after its cap
        var finalOwed = _awaitingRest && state == STATE_RECOGNIZING;
        if (finalOwed) {
            _awaitingRest = false;
            _upload.sendFinal();
        }
        Deferred.clear();
        _waitTimer.stop();
        idle.stop();
        _tickTimer.stop();
        _recorder.stop();
        stopVoice();
        _player.stop();
        _upload.stop();
        abandon(_startRequest);
        _startRequest = null;
        abandon(_replyRequest);
        _replyRequest = null;
        abandon(_pingRequest);
        _pingRequest = null;
        _cancel.end();
        pairing.pause();
        // What is on its way is dropped - but not START's "final" (everything else is given up above). Whether a
        // request made while the app stops leaves the watch is the watch's; given up above, it is not sent again
        if (!finalOwed) {
            _client.cancelAll();
        }
    }

    // --- pairing ------------------------------------------------------------------------------

    //! The menu offers "Pair again" only to a paired watch
    function canPairAgain() as Boolean {
        return Settings.key() != null && state != STATE_PAIRING;
    }

    //! "Pair again" from the menu: Home Assistant is told first, with the key - it revokes the key
    //! and shows that the watch needs pairing (protocol 3); then the key goes and the code shows.
    //! Told or not (no phone at the moment), typing the code replaces the key in Home Assistant
    function pairAgain() as Void {
        if (!canPairAgain()) {
            return;
        }
        _client.repair(method(:onRepairSent));
        reconnect();
    }

    //! Nothing to do with the answer: the pairing has started either way
    function onRepairSent(result as Result) as Void {
    }

    private function reconnect() as Void {
        // A late answer of the old key must not reach the new pairing (a 401 would delete the new key)
        abandon(_pingRequest);
        _pingRequest = null;
        Settings.clearKey();
        Settings.clearPairingInProgress();
        stopCommand();
        endCancel();  // its late answer would take the screen
        pairing.clearNotice();
        beginPairing();
    }

    private function beginPairing() as Void {
        setState(STATE_PAIRING, SHOW_NOW);
        error = "";
        // A note of the conversation is not drawn under the pairing screen: left there, BACK would only take it away
        popup = "";
        _popupUntil = 0;
        stopPulse();
        // No idle time while pairing goes on on screen - an "Exit?" already up keeps its countdown
        if (!_askingExit) {
            stopIdle();
        }
        if (_inBackground) {
            // Nothing asks the house unseen: the pairing starts on return (onForeground); meanwhile the app
            // closes in the background as always
            if (!_askingExit) {
                idle.arm(Settings.idleExitMs());
            }
            pairing.startOnReturn();
            return;
        }
        pairing.begin();
    }

    //! Pairing stopped by itself (gave up, or an error asking again does not help): the note stays, the app
    //! closes after its idle time
    function onPairingGaveUp() as Void {
        armIdleExit(Settings.idleExitMs());
    }

    //! A new watch for Home Assistant, with a new conversation: the old one goes from the screen
    //! too (it may show the house to whoever holds a removed watch)
    function onPaired() as Void {
        history = [] as Array<HistoryEntry>;
        heard = "";
        reply = "";
        answeredEmpty = false;
        error = "";
        commandCount++;
        _lastCommandAt = null;
        setState(STATE_IDLE, SHOW_NOW);
        buzz(BUZZ_REPLY);
        showPopup(POPUP_PAIRED, Settings.text(Rez.Strings.PairDone), POPUP_MS);
        armIdleExit(Settings.idleExitMs());
    }

    // --- input --------------------------------------------------------------------------------

    //! START: send the command, interrupt the reply and speak, or the next command
    function onSelect() as Void {
        if (cancelShowing()) {
            // The cancel's answer first (up to CANCEL_CONFIRM_MS, then shown for VOICE_POPUP_MS): a new
            // command would drop it or hide it, and a command too late to stop would run unsaid
            return;
        }
        if (state == STATE_PAIRING) {
            if (pairing.code.length() == 0) {
                stopIdle();  // pairing goes on on screen: no idle time
                pairing.begin();
            }
        } else if (state == STATE_LISTENING) {
            finishListening();
        } else if (state == STATE_PLAYING || state == STATE_LOADING_VOICE) {
            stopVoice();
            listen();
        } else if (state == STATE_IDLE || (state == STATE_ERROR && canRetry)) {
            listen();
        }
    }

    //! BACK cancels the current step; on the idle screen it closes the app (returns false)
    function onBack() as Boolean {
        if (popup.length() > 0) {
            dismissPopup();
            return true;
        }
        if (state == STATE_LISTENING || state == STATE_RECOGNIZING) {
            // Home Assistant may not have the command yet: it is asked to cancel it, and says whether
            // it did - the screen says what it answered, never more
            var session = _session;
            stopCommand();
            setState(STATE_IDLE, SHOW_NOW);
            startCancel(session);
            armIdleExit(Settings.idleExitMs());
            WatchUi.requestUpdate();
            return true;
        }
        if (state == STATE_SENDING || state == STATE_LOADING_VOICE || state == STATE_PLAYING) {
            // The agent has the command (a gate, a lock, the car): BACK only stops waiting for the
            // reply, or its voice - it must not look like a cancel
            var voice = state != STATE_SENDING;
            stopCommand();
            setState(STATE_IDLE, SHOW_NOW);
            if (voice) {
                showPopup(POPUP_STOPPED, Settings.text(Rez.Strings.Stopped), VOICE_POPUP_MS);
            } else {
                showPopup(POPUP_COMMAND_SENT, Settings.text(Rez.Strings.CommandSent), VOICE_POPUP_MS);
            }
            armIdleExit(Settings.idleExitMs());
            WatchUi.requestUpdate();
            return true;
        }
        return false;
    }

    //! UP / DOWN or a drag: the view scrolls the conversation, and reading counts as use - the idle
    //! time starts again
    function onScrollInput() as Boolean {
        if (state == STATE_IDLE || state == STATE_ERROR) {
            // Through armIdleExit: from our menu ("Text only") the countdown waits for the menu to close
            armIdleExit(Settings.idleExitMs());
        }
        return false;
    }

    //! "Text only" from the menu: the switch shows the state, so no popup - as Garmin's own menus;
    //! the speaker sign above the status shows the mode afterwards
    function setTextOnly(on as Boolean) as Void {
        onScrollInput();
        applyTextOnly(on);
        WatchUi.requestUpdate();
    }

    //! A quick switch without a view to show it (for a long press on the status line, later): with
    //! a popup
    function toggleTextOnly() as Void {
        if (onScrollInput()) {
            return;
        }
        var on = !Settings.textOnly();
        if (applyTextOnly(on)) {
            showPopup(on ? POPUP_TEXT_ONLY : POPUP_VOICE,
                Settings.text(on ? Rez.Strings.ModeTextOnly : Rez.Strings.ModeVoiceText), POPUP_MS);
        }
    }

    //! Also the setting in the Connect IQ app; a voice playing stops at once. False without a speaker
    private function applyTextOnly(on as Boolean) as Boolean {
        if (!Capabilities.hasSpeaker()) {
            return false;
        }
        Settings.setTextOnly(on);
        if (on && (state == STATE_PLAYING || state == STATE_LOADING_VOICE)) {
            stopVoice();
            done();
        }
        return true;
    }

    // --- a command ----------------------------------------------------------------------------

    function listen() as Void {
        // Away from the screen (the watch face): nothing listens unseen - idle, the idle time running, START
        // on return (opening the app, "keep listening", a failed voice's note - every way ends here); first,
        // whatever covers the app
        if (_inBackground) {
            setState(STATE_IDLE, SHOW_NOW);
            armIdle();
            WatchUi.requestUpdate();
            return;
        }
        // Opening the app or "keep listening" after a reply while the menu is on top: no microphone
        // under the menu - idle until START
        if (_covered) {
            setState(STATE_IDLE, SHOW_NOW);
            _idleWhenShown = true;
            if (!_inBackground && !_askingExit && !idle.armed && !idle.menu) {
                armMenuLimit();  // the menu on screen has its limit, whatever ended it before
            }
            WatchUi.requestUpdate();
            return;
        }
        idle.stop();
        stopPulse();
        _waitTimer.stop();
        _listenAfterNote = false;
        keepCurrentInHistory();
        heard = "";
        reply = "";
        answeredEmpty = false;
        error = "";
        errorHint = "";
        popup = "";
        commandCount++;
        _upload.stop();
        abandon(_startRequest);
        _startRequest = null;
        abandon(_replyRequest);
        _replyRequest = null;
        _finalPending = false;
        _awaitingRest = false;
        endCancel();
        _inputEnded = false;
        _speech = false;
        _textOnly = Settings.textOnly();
        // The command's requests carry their time since this START (the integration logs it)
        _client.timing = new CommandTiming(System.getTimer());
        _session = Ids.random();
        _upload.begin(_session, _textOnly);
        buzz(BUZZ_LISTEN);  // before the microphone opens - not in the recording
        if (!_recorder.start(method(:onAudioData), method(:onRecordingDone))) {
            fail(Settings.text(Rez.Strings.ErrMicStart), true);
            return;
        }
        // Home Assistant listens from START, not from the microphone's first audio (2.5-3.5 s
        // after START on the fēnix 8, measured with beta 1.7.22). After the microphone has started:
        // sent before, a microphone that fails would leave the command open in Home Assistant until
        // its cap. Only a signal - not one of the chunks in flight, not sent again, its answer
        // ignored: the first real chunk gets any error, as without it
        var start = new AnswerRequest(method(:onCommandStarted));
        _startRequest = start;
        _client.startCommand(_session, _textOnly, start.method(:onResult), start.method(:wanted));
        setState(STATE_LISTENING, SHOW_NOW);
        startTicks();
        // Its own deadline, not the wait timer: the first audio re-arms that one for "nothing said"
        _listenUntil = System.getTimer() + LISTEN_CAP_MS;
        _answerUntil = 0;
        _finalsAgain = 0;
        WatchUi.requestUpdate();
    }

    //! "New conversation" after 5 minutes: Home Assistant has forgotten the earlier one
    private function keepCurrentInHistory() as Void {
        if (heard.length() > 0) {
            var entry = HistoryEntry.exchange(heard, state == STATE_ERROR ? error : reply, state == STATE_ERROR);
            entry.empty = answeredEmpty && state != STATE_ERROR;
            history.add(entry);
        }
        var now = System.getTimer();
        if (_lastCommandAt != null && now - _lastCommandAt > CONVERSATION_TIMEOUT_MS && history.size() > 0
                && history[history.size() - 1].kind != ENTRY_DIVIDER) {
            history.add(HistoryEntry.divider());
        }
        _lastCommandAt = now;
        while (history.size() > HISTORY_SIZE) {
            history = history.slice(1, null);
        }
    }

    //! The empty start's answer: nothing to do (see listen)
    function onCommandStarted(result as Result) as Void {
    }

    //! Listening, or after START until the integration has the command
    private function takingAudio() as Boolean {
        return state == STATE_LISTENING || state == STATE_RECOGNIZING;
    }

    function onAudioData(data as ByteArray) as Void {
        // What the microphone still hands over after the command is known stays on the watch:
        // sent, it took the phone's bandwidth from the reply (up to 16 kB)
        if (!takingAudio() || _inputEnded) {
            return;
        }
        if (!_upload.hasAudio()) {
            waitThen(NO_SPEECH_MS, method(:onNoSpeech));
        }
        _upload.add(data);
        sendChunk(false);
    }

    function onRecordingDone(ok as Boolean) as Void {
        if (!ok && state == STATE_LISTENING) {
            fail(Settings.text(Rez.Strings.ErrMicStopped), true);
        } else if (_awaitingRest && state == STATE_RECOGNIZING) {
            sendFinal();
        }
    }

    //! START or the watch's own cap. "Recognising" at once - the press shows, not only when the text
    //! comes back; "final" only once the microphone has handed over what it still holds: sent at
    //! once, the last words of a command were cut
    function finishListening() as Void {
        if (state != STATE_LISTENING) {
            return;
        }
        _finalPending = true;
        _awaitingRest = true;
        _answeredAt = System.getTimer();
        var timing = _client.timing;
        if (timing != null) {
            // The press, not "final" (up to REST_WAIT_MS later)
            timing.endMs = _answeredAt - timing.startedAt;
        }
        startAnswerDeadline();
        setState(STATE_RECOGNIZING, SHOW_NOW);
        WatchUi.requestUpdate();
        // The flags first: stopping may hand over the rest and report the end at once
        waitThen(REST_WAIT_MS, method(:sendFinal));
        _recorder.stop();
    }

    //! The microphone is done (or did not say so in time): the rest with "final"
    function sendFinal() as Void {
        if (!_awaitingRest || state != STATE_RECOGNIZING) {
            return;
        }
        _awaitingRest = false;
        _waitTimer.stop();
        sendChunk(true);
    }

    //! A chunk while the command is being taken (Upload: up to CHUNKS_IN_FLIGHT at a time). "final"
    //! only from here, and only from START, the listening cap or its answer asking for it again - never
    //! from Upload's own ways (a resend, an abandoned chunk, an error)
    private function sendChunk(final as Boolean) as Void {
        if (!takingAudio()) {
            return;
        }
        if (final) {
            _upload.sendFinal();
        } else {
            _upload.sendNext();
        }
    }

    //! Lost on the way through the phone - not refused by Home Assistant. Not "no phone": that
    //! answer comes at once (0.02 s) and stays until Bluetooth is back
    private function lost(result as Result) as Boolean {
        return result.kind == RESULT_TIMEOUT || result.kind == RESULT_LOST;
    }

    //! A chunk request without an answer for CHUNK_ANSWER_MS counts as lost (from the ticks while
    //! listening; `now` from the caller, so the tests need not wait)
    function checkChunks(now as Number) as Void {
        if (!takingAudio()) {
            return;
        }
        if (!_upload.check(now)) {
            fail(Messages.describe(new Result(RESULT_TIMEOUT, 0, null)), true);
        }
    }

    //! "Recognising" or "Thinking" with no answer from the house for NO_ANSWER_MS: a connection
    //! error START may fix; the second in a row says to reopen the app (what helped on the watch).
    //! "Thinking" past ANSWER_CAP_MS while the house still answers is a slow command, not a lost
    //! house: the command may have run, so no "try again" (it could run twice) - START still takes the
    //! next command. From the ticks;
    //! `now` from the caller, so the tests need not wait
    function checkAnswers(now as Number) as Void {
        if (state != STATE_RECOGNIZING && state != STATE_SENDING) {
            return;
        }
        var answering = now - _answeredAt <= NO_ANSWER_MS;
        if (answering && (_answerUntil == 0 || now < _answerUntil)) {
            return;
        }
        if (answering && state == STATE_SENDING) {
            _noAnswers = 0;  // the connection works: the count of lost houses starts again
            fail(Settings.text(Rez.Strings.ErrSlow), true);
            errorHint = Settings.text(Rez.Strings.SlowHint);
            return;
        }
        _noAnswers++;
        fail(Settings.text(Rez.Strings.ErrTimeout), true);
        if (_noAnswers >= 2) {
            errorHint = Settings.text(Rez.Strings.ReopenToRetry);
        }
    }

    //! For the tests only: the animation's ticks run (they keep the waits checked)
    function animating() as Boolean {
        return _animating;
    }

    //! For the tests only: the house's last answer at a given time (the answers themselves take
    //! the clock, which a test cannot move)
    function setAnsweredAt(time as Number) as Void {
        _answeredAt = time;
    }

    //! Listening ends by itself at LISTEN_CAP_MS, even while speech goes on (a radio, wind)
    function checkListening(now as Number) as Void {
        if (state == STATE_LISTENING && now >= _listenUntil) {
            finishListening();
        }
    }

    //! The end of listening, by START, the cap or Home Assistant: the reply text is due within
    //! ANSWER_CAP_MS, answers on the way do not move it
    private function startAnswerDeadline() as Void {
        if (_answerUntil == 0) {
            _answerUntil = System.getTimer() + ANSWER_CAP_MS;
        }
    }

    //! The empty "final" again, once its moment has passed
    function sendFinalAgain() as Void {
        if (state == STATE_RECOGNIZING && _finalPending && !_awaitingRest) {
            sendChunk(true);
        }
    }

    //! A chunk's answer (Upload has taken it off the requests in flight): what it means for the command
    function onChunk(request as ChunkRequest, result as Result) as Void {
        if (!takingAudio()) {
            return;
        }
        if (!result.ok()) {
            if (!(lost(result) && _upload.resend(request))) {
                failRequest(result);
            }
            return;
        }
        _answeredAt = System.getTimer();
        if (result.flag("speech")) {
            _speech = true;
        }
        var answer = result.text("state");
        if (answer.equals("heard")) {
            startAnswerDeadline();
            // The recording is in Home Assistant: not kept for the rest of the command, and chunks
            // still on their way are not resent
            _upload.stop();
            heard = result.text("heard");
            // The state first: stopping the microphone hands over what it still holds
            setState(STATE_SENDING, SHOW_WAITING);
            _recorder.stop();
            _waitTimer.stop();
            buzz(BUZZ_SENT);
            askReply();
        } else if (answer.equals("nothing")) {
            notHeard();
        } else if (answer.equals("recognizing")) {
            // Home Assistant has ended the command (silence) and another request waits for the
            // text (protocol 5): stop listening now; a "listening" without the text later asks
            // again with an empty "final"
            if (state == STATE_LISTENING) {
                startAnswerDeadline();
                setState(STATE_RECOGNIZING, SHOW_WAITING);
                _finalPending = true;
                _awaitingRest = false;
                _inputEnded = true;
                _waitTimer.stop();
                _recorder.stop();
            }
        } else if (_finalPending && !_awaitingRest && !request.final) {
            sendChunk(true);
        } else if (_finalPending && !_awaitingRest) {
            // "final" answered without the text: the empty "final" again after a moment, a few
            // times only - the answer deadline ends it anyway
            _finalsAgain++;
            if (_finalsAgain > FINALS_AGAIN) {
                fail(Settings.text(Rez.Strings.ErrTimeout), true);
                return;
            }
            waitThen(FINAL_AGAIN_MS, method(:sendFinalAgain));
        } else {
            sendChunk(false);
        }
        WatchUi.requestUpdate();
    }

    //! Only when the integration answers and has heard no speech
    function onNoSpeech() as Void {
        if (state == STATE_LISTENING && !_speech && _upload.sentAny()) {
            notHeard();
        }
    }

    //! The reply poll of this command; the one before it, if any, is given up
    private function askReply() as Void {
        abandon(_replyRequest);
        var request = new AnswerRequest(method(:onReply));
        _replyRequest = request;
        _client.reply(_session, request.method(:onResult));
    }

    private function abandon(request as AnswerRequest?) as Void {
        if (request != null) {
            request.abandoned = true;
        }
    }

    function onReply(result as Result) as Void {
        _replyRequest = null;
        if (state != STATE_SENDING) {
            return;
        }
        if (!result.ok()) {
            failRequest(result);
            return;
        }
        _answeredAt = System.getTimer();
        if (result.text("state").equals("waiting")) {
            askReply();
            return;
        }
        _noAnswers = 0;
        if (result.text("state").equals("nothing")) {
            notHeard();
            return;
        }
        if (!result.hasField("reply")) {
            // Neither "waiting", "nothing" nor a reply: not taken for one. The protocol agreed (the
            // headers), so the versions drifted apart - updating the integration is what helps; START does not
            failRequest(new Result(RESULT_UPDATE_INTEGRATION, 200, null));
            return;
        }
        reply = result.text("reply");
        answeredEmpty = reply.length() == 0;
        stopTicks();
        buzz(BUZZ_REPLY);
        WatchUi.requestUpdate();
        // An empty reply has no voice, whatever the flag says (Home Assistant makes no speech of nothing)
        if (result.flag("audio") && !Settings.textOnly() && reply.length() > 0) {
            setState(STATE_LOADING_VOICE, SHOW_WAITING);
            var voice = new Voice(_client, _player, _session, Settings.volume(), method(:onVoicePlaying),
                method(:onVoiceWaiting), method(:onVoiceEnd), method(:voiceHoldLeft));
            _voice = voice;
            voice.start(System.getTimer());
            runTicks();
        } else {
            done();
        }
    }

    //! The voice plays (or plays on after a stall that showed)
    function onVoicePlaying() as Void {
        setState(STATE_PLAYING, SHOW_AFTER_HOLD);
        WatchUi.requestUpdate();
    }

    //! A stall that lasted: "Loading voice" again; the reply stays on screen
    function onVoiceWaiting() as Void {
        setState(STATE_LOADING_VOICE, SHOW_NOW);
        WatchUi.requestUpdate();
    }

    //! The voice starts, and plays on after a stall, with its screen: after the waiting look's minimum
    function voiceHoldLeft(now as Number) as Number {
        return shown.holdLeft(now);
    }

    //! A voice that failed is not a failed command: the reply is on screen - a short note and the
    //! error vibration (the user may be listening, not looking), then as after any reply
    function onVoiceEnd(end as VoiceEnd) as Void {
        _voice = null;
        if (end == VOICE_UNAUTHORIZED) {
            // The watch was removed meanwhile: pair now, or the next START would open the
            // microphone only to be refused
            reconnect();
            return;
        }
        var failed = end == VOICE_NOT_ARRIVED || end == VOICE_CUT_OFF;
        if (failed && Settings.listenAfterReply()) {
            // "Keep listening": the failure is said first - the microphone opens after its note, not
            // under it. The idle time runs meanwhile, so BACK on the note leaves the app as after a reply
            setState(STATE_IDLE, SHOW_AFTER_HOLD);
            stopTicks();
            armIdleExit(Settings.idleExitMs());
            showVoiceFailed(end);
            _listenAfterNote = true;
            waitThen(VOICE_POPUP_MS, method(:listenAfterVoiceNote));
            return;
        }
        done();
        if (failed) {
            showVoiceFailed(end);
        }
    }

    private function showVoiceFailed(end as VoiceEnd) as Void {
        buzz(BUZZ_ERROR);
        showPopup(POPUP_VOICE_FAILED, Settings.text(end == VOICE_NOT_ARRIVED
            ? Rez.Strings.VoiceNotArrived : Rez.Strings.VoiceCutOff), VOICE_POPUP_MS);
    }

    //! The note of a failed voice has been shown: "keep listening" goes on - unless BACK, START or the
    //! menu came meanwhile
    function listenAfterVoiceNote() as Void {
        if (!_listenAfterNote || state != STATE_IDLE) {
            return;
        }
        _listenAfterNote = false;
        popup = "";
        _popupUntil = 0;
        listen();
    }

    //! The voice's limits, a stall and its revival (from the ticks; `now` from the caller, so the
    //! tests need not wait)
    function checkVoice(now as Number) as Void {
        if (_voice != null) {
            (_voice as Voice).check(now);
        }
    }

    private function stopVoice() as Void {
        if (_voice != null) {
            (_voice as Voice).stop();
            _voice = null;
        }
    }

    private function stopCommand() as Void {
        // "final" means "run it" to the integration - only START or the listening cap send it; the
        // microphone's end, reported while it stops here, must not
        _awaitingRest = false;
        _finalPending = false;
        _upload.stop();
        abandon(_startRequest);
        _startRequest = null;
        // A reply poll still open belongs to this command: its late answer must not land on the next
        abandon(_replyRequest);
        _replyRequest = null;
        _waitTimer.stop();
        _recorder.stop();
        stopVoice();
        _player.stop();
        stopTicks();
    }

    // --- cancel (protocol 7) -------------------------------------------------------------------

    private function startCancel(session as String) as Void {
        showPopup(POPUP_CANCELLING, Settings.text(Rez.Strings.Cancelling), 0);
        runTicks();
        _cancel.start(session);
    }

    //! The cancel's one answer: what the screen says, and after "too late" the command's reply
    function onCancelAnswer(answer as CancelAnswer, heard as String) as Void {
        if (answer == CANCEL_DONE) {
            showPopup(POPUP_CANCELLED, Settings.text(Rez.Strings.Cancelled), VOICE_POPUP_MS);
        } else if (answer == CANCEL_TOO_LATE) {
            // The agent has it: what it does happens. "Too late" first, on its own - the reply is
            // usually there already and would come in under it - then the usual "Thinking" and reply
            self.heard = heard;
            showPopup(POPUP_TOO_LATE, Settings.text(Rez.Strings.TooLate), VOICE_POPUP_MS);
            waitThen(VOICE_POPUP_MS, method(:afterTooLate));
        } else {
            showPopup(POPUP_NOT_CONFIRMED, Settings.text(Rez.Strings.CancelNotConfirmed), VOICE_POPUP_MS);
        }
    }

    //! "Too late" has been read: the command's reply, as after any command
    function afterTooLate() as Void {
        if (state != STATE_IDLE) {
            return;
        }
        if (popup.length() > 0 && popupKind == POPUP_TOO_LATE) {
            dismissPopup();
        }
        if (!_askingExit) {
            stopIdle();  // a command again: no idle time - an "Exit?" already up keeps its countdown
        }
        startAnswerDeadline();
        // BACK stopped the ticks: without them nothing would notice a reply poll lost on the way
        _answeredAt = System.getTimer();
        setState(STATE_SENDING, SHOW_WAITING);
        startTicks();
        askReply();
    }

    //! The cancel is not over for the user until its answer has been read: waiting for it, or its
    //! answer on the screen (START would take it away at once)
    private function cancelShowing() as Boolean {
        return _cancel.active() || (popup.length() > 0 && (popupKind == POPUP_CANCELLED
            || popupKind == POPUP_TOO_LATE || popupKind == POPUP_NOT_CONFIRMED));
    }

    //! On every tick: no answer within CANCEL_CONFIRM_MS, or the moment to send again after a failure
    function checkCancel(now as Number) as Void {
        _cancel.check(now);
    }

    //! The cancel is over (a new command, pairing): its late answer reaches nothing
    private function endCancel() as Void {
        _cancel.end();
    }

    // --- endings ------------------------------------------------------------------------------

    private function done() as Void {
        setState(STATE_IDLE, SHOW_AFTER_HOLD);
        stopTicks();
        if (Settings.listenAfterReply()) {
            listen();
            return;
        }
        armIdleExit(Settings.idleExitMs());
        WatchUi.requestUpdate();
    }

    //! Nothing said: a note, not a failure - the app waits for START
    private function notHeard() as Void {
        stopCommand();
        buzz(BUZZ_REPLY);
        setState(STATE_IDLE, SHOW_AFTER_HOLD);
        // A popup, not a note in the conversation, where it would fall below the anchored command,
        // out of sight; it stays until START (which listens again) or BACK
        showPopup(POPUP_NOT_HEARD, Settings.text(Rez.Strings.NotHeard), 0);
        armIdleExit(Settings.idleExitMs());
        WatchUi.requestUpdate();
    }

    private function failRequest(result as Result) as Void {
        if (result.kind == RESULT_UNAUTHORIZED) {
            reconnect();
            return;
        }
        fail(Messages.describe(result), Messages.retryHelps(result));
    }

    //! The app stays open after any number of errors - the idle countdown closes it, as always
    //! (closing by itself after two errors came before the message could be read)
    private function fail(message as String, retryHelps as Boolean) as Void {
        stopCommand();
        buzz(BUZZ_ERROR);
        setState(STATE_ERROR, SHOW_AFTER_HOLD);
        error = message;
        errorHint = retryHelps ? Settings.text(Rez.Strings.StartToRetry) : "";
        canRetry = retryHelps;
        armIdleExit(Settings.idleExitMs());
        WatchUi.requestUpdate();
    }

    // --- timers -------------------------------------------------------------------------------

    //! The state at once; the screen by ShownState's rules - the ticks run until it has caught up
    private function setState(next as State, kind as ShowKind) as Void {
        state = next;
        shown.change(next, kind, System.getTimer());
        if (!shown.settled()) {
            runTicks();
        }
    }

    private function waitThen(ms as Number, callback as Method() as Void) as Void {
        _waitTimer.stop();
        _waitTimer.start(callback, ms, false);
    }

    //! The menu (or its YES / NO) covers the app. Listening ends quietly, as with BACK - no
    //! "nothing heard"; a command already sent goes on (the house has it), its reply shows on return.
    //! Under the menu nothing starts listening and the idle time stands still - its countdown would
    //! vibrate unseen and close the app while the menu is in use (seen on the fēnix 8)
    function onCovered() as Void {
        _covered = true;
        _listenAfterNote = false;
        if (state == STATE_LISTENING) {
            stopCommand();
            setState(STATE_IDLE, SHOW_NOW);
            _idleWhenShown = true;
        }
        if (idle.armed) {
            idle.stop();
            _idleWhenShown = true;
        }
        if (!_inBackground) {
            armMenuLimit();
        }
    }

    //! Back on the app's screen: the idle time starts again, in full (while pairing: its limit)
    function onUncovered() as Void {
        _covered = false;
        if (idle.menu) {
            idle.stop();  // the menu's limit ends with the menu: the idle time of the app's own screen follows
        }
        if (_idleWhenShown) {
            _idleWhenShown = false;
            armIdle();
        }
    }

    //! The idle time of the setting - for an idle app (or one showing an error), and a pairing that does not go
    //! on (gave up, stopped on an error); not while pairing goes on on screen, nor during a command (a menu
    //! closed during "too late"'s reply must not start it)
    private function armIdle() as Void {
        if (idleAllowed()) {
            armIdleExit(Settings.idleExitMs());
        }
    }

    private function idleAllowed() as Boolean {
        return state == STATE_IDLE || state == STATE_ERROR || (state == STATE_PAIRING && !pairing.isActive());
    }

    //! The idle time stops (pairing goes on on screen, a command); under our menu on screen its own limit runs
    //! instead - stopping the idle time must not leave the menu with none
    private function stopIdle() as Void {
        idle.stop();
        if (_covered && !_inBackground) {
            armMenuLimit();
        }
    }

    //! The system took the app to the background (the watch face, the app switcher): nothing goes
    //! on unseen - pairing stops asking the house, listening ends quietly. A command already sent
    //! goes on; the idle time keeps running, so the app also closes in the background
    function onBackground() as Void {
        if (_inBackground) {
            return;
        }
        _inBackground = true;
        _listenAfterNote = false;
        if (idle.menu) {
            // Away (when told) the idle time covers the menu, as before it had a limit - one timer, and the idle
            // time's rules: none during a command
            idle.stop();
        }
        if (state == STATE_PAIRING) {
            // No idle time only while pairing goes on on screen - away, the app closes as always
            pairing.pause();
            if (!idle.armed) {
                idle.arm(Settings.idleExitMs());
            }
        } else if (state == STATE_LISTENING) {
            stopCommand();
            setState(STATE_IDLE, SHOW_NOW);
            armIdle();
        } else if (_covered && !idle.armed && (state == STATE_IDLE || state == STATE_ERROR)) {
            // Our menu had stopped the idle time; away from the screen an idle app closes as always (armed
            // here directly: armIdleExit waits for the menu to close). A command in progress has none
            idle.arm(Settings.idleExitMs());
        }
    }

    //! Back on screen: pairing goes on with the same pairing
    function onForeground() as Void {
        if (!_inBackground) {
            return;
        }
        _inBackground = false;
        if (state == STATE_PAIRING && pairing.resumesOnReturn()) {
            // The pairing goes on on screen: no idle time - unless "Exit?" went up while away, whose countdown goes
            // on ("No" stops it); one that gave up keeps its own
            if (!_askingExit) {
                stopIdle();
            }
            pairing.resume();
        } else if (state == STATE_PAIRING && !pairing.isActive() && !Settings.houseUrl().equals(pairing.address())) {
            // The address changed in the Connect IQ app while away (it was not read then): a stopped pairing starts
            // again with it, as on screen. Only the address - on screen any save of the settings starts it (the user
            // acting, as START), away only what can be compared on return
            pairing.restart();
            if (pairing.isActive() && !_askingExit) {
                stopIdle();
            }
        } else if (_covered && !_askingExit) {
            // Back under our menu on screen: the idle time stands still (its countdown would close the app while
            // the menu is in use), and the menu has its limit - away it ended, and during a command nothing else
            // brings it back. Not when "Exit?" went up while away: its countdown goes on, or nothing would close it
            if (idle.armed) {
                idle.stop();
                _idleWhenShown = true;
            }
            if (!idle.menu) {
                armMenuLimit();
            }
        }
    }

    //! Our menu's own limit: with no action for MENU_IDLE_MS the menu is no longer in use, and the app's idle time
    //! runs under it ("Exit?" over the menu) - a menu left open does not keep the app open (on screen, or away with
    //! the system not telling). Nothing is taken off: the app never risks taking its own view
    private function armMenuLimit() as Void {
        idle.armMenu(MENU_IDLE_MS, method(:onMenuIdle));
    }

    //! An action in our menu (a choice, paging past its end, "No" to its question): the menu is in use - the idle
    //! time stands still again and the limit starts again. Not away, where the idle time covers the menu, nor
    //! under "Exit?", whose countdown goes on
    function onMenuUsed() as Void {
        if (_covered && !_inBackground && !_askingExit) {
            armMenuLimit();  // the same timer: the idle time stops with it
        }
    }

    //! The menu's limit ran out: the app's idle time runs under the menu - not during a command or a pairing going
    //! on, which have none (a command's end starts the limit again)
    function onMenuIdle() as Void {
        if (!_covered) {
            return;  // the menu is gone already: its idle time started when it closed
        }
        if (idleAllowed()) {
            idle.arm(Settings.idleExitMs());
        }
    }

    //! True while our own menu (or its YES / NO) covers the app - not the system
    function menuOpen() as Boolean {
        return _covered;
    }

    private function armIdleExit(ms as Number) as Void {
        if (_askingExit) {
            return;  // "Exit?" is up: its countdown goes on - starting the idle time over would undo the 10 s it says
        }
        if (_covered && !_inBackground) {
            _idleWhenShown = true;  // starts when the menu closes
            if (!idle.menu && !idle.armed) {
                armMenuLimit();  // and the menu has its limit (after "No" to a question over it, say) - unless its
                                 // limit ran out and the idle time runs under it
            }
            return;
        }
        // Away from the screen the idle time runs even under our menu - the app closes in the background as
        // always; back on screen under the menu, onForeground stops it again
        idle.arm(ms);
        updatePulse();
    }

    //! The countdown before closing on idle starts: it covers a popup, and the view puts up the
    //! watch's own question (`onAskExit`) - its yes / no come back to answerExit
    function onIdleWarning() as Void {
        if (_askingExit) {
            return;  // the question is up already: not a second one over it
        }
        popup = "";
        buzz(BUZZ_WARNING);
        _askingExit = true;
        var ask = onAskExit;
        if (ask != null) {
            ask.invoke();
        }
    }

    //! Each second of "Exit?"'s countdown: a question gone with no answer - BACK on it, which tells the app
    //! nothing - is taken as "No" (over our menu nothing else would notice; over the app's own view its onShow does)
    function onCountdownTick() as Void {
        var gone = exitQuestionGone;
        // Not away: BACK cannot be pressed there, and a question the watch did not put up while away must not read
        // as gone - the countdown closes the app, as it said
        if (_askingExit && !_inBackground && gone != null && gone.invoke()) {
            answerExit(false);
        }
    }

    //! The question's text: "Exit?" and, under it, when the app closes by itself - the seconds from
    //! IDLE_COUNTDOWN_MS, the one place they are set
    function exitQuestion() as String {
        return Settings.text(Rez.Strings.ExitQuestion) + "\n"
            + Lang.format(Settings.text(Rez.Strings.ExitNote), [IDLE_COUNTDOWN_MS / 1000]);
    }

    //! The question answered: yes - the app closes now; no - it stays, the idle time starts again
    function answerExit(yes as Boolean) as Void {
        if (!_askingExit) {
            return;
        }
        _askingExit = false;
        if (yes) {
            idle.exit();
        } else {
            // The countdown stops; the idle time starts again - at once, or (under our menu on screen) after the
            // menu's limit, which runs whatever the state (a pairing or a command has no idle time of its own)
            stopIdle();
            armIdle();
            WatchUi.requestUpdate();
        }
    }

    //! The question is on top of the app (its view is hidden by it, not by the system)
    function askingExit() as Boolean {
        return _askingExit;
    }

    //! The app's view shows again: a question still unanswered went away without yes or no - as no
    function onExitQuestionGone() as Void {
        answerExit(false);
    }

    //! Vibration cues by the "vibration" setting: 0 full, 1 minimal (reply, error, the countdown -
    //! the default), 2 off
    private function buzz(kind as Buzz) as Void {
        var level = Settings.number("vibration", 1);
        if (level == 2 || (level == 1 && (kind == BUZZ_LISTEN || kind == BUZZ_SENT))) {
            return;
        }
        Haptics.vibrate(kind);
    }

    //! Nothing said or answered yet: the screen shows only "Press START to speak"
    function isEmpty() as Boolean {
        return history.size() == 0 && heard.length() == 0 && reply.length() == 0 && error.length() == 0;
    }

    //! The START arc: it blinks where nothing is to be read or heard
    //! and START is the only step - an empty conversation, "nothing heard", an error START may fix;
    //! it shines where START works but is not the only step; none where START does nothing
    function waitingForStart() as Boolean {
        return (state == STATE_IDLE && (isEmpty() || (popup.length() > 0 && _popupUntil == 0)))
            || (state == STATE_ERROR && canRetry);
    }

    private function updatePulse() as Void {
        if (waitingForStart()) {
            startPulse();
        } else {
            stopPulse();
        }
    }

    //! The blink: on, then off, PULSE_MS each; on again whenever the pulse is not running. Half a
    //! tick of slack - a timer may fire a little early
    function stepPulse(now as Number) as Void {
        if (!pulsing) {
            pulseOn = true;
            _pulseAt = now;
        } else if (now - _pulseAt >= PULSE_MS - TICK_MS / 2) {
            pulseOn = !pulseOn;
            _pulseAt = now;
        }
    }

    private function startPulse() as Void {
        if (!pulsing) {
            pulseOn = true;
            _pulseAt = System.getTimer();
        }
        if (!_ticking) {
            _ticking = true;
            _tickTimer.start(method(:onTick), PULSE_MS, true);
        }
        pulsing = true;
    }

    private function stopPulse() as Void {
        if (pulsing) {
            pulsing = false;
            _tickTimer.stop();
            _ticking = false;
            _fastTicks = false;
            if (fastTicksNeeded()) {
                runTicks();  // a timed popup still has to go, or the screen has to catch up
            }
        }
    }

    //! The fast ticks: an animation, a timed popup, the screen catching up with the state, the
    //! voice (its limits, a stall and its revival), or a request's answer waiting (net/Deferred)
    private function fastTicksNeeded() as Boolean {
        return _animating || (popup.length() > 0 && _popupUntil > 0) || !shown.settled() || _voice != null
            || Deferred.pending() || _cancel.active();
    }

    private function startTicks() as Void {
        tick = 0;
        _animating = true;
        runTicks();
    }

    private function stopTicks() as Void {
        _animating = false;
        if (!fastTicksNeeded()) {
            _tickTimer.stop();
            _ticking = false;
            _fastTicks = false;
        }
    }

    private function runTicks() as Void {
        if (!_ticking || !_fastTicks) {
            _tickTimer.stop();
            _ticking = true;
            _fastTicks = true;
            _tickTimer.start(method(:onTick), TICK_MS, true);
        }
    }

    function onTick() as Void {
        Deferred.flush();
        var now = System.getTimer();
        tick++;
        WatchClock.look(now);  // ties the clock's ms closer while the ticks run
        stepPulse(now);
        checkChunks(now);
        checkListening(now);
        checkAnswers(now);
        checkVoice(now);
        checkCancel(now);
        var changed = shown.update(now);
        if (popup.length() > 0 && _popupUntil > 0 && now >= _popupUntil) {
            popup = "";
            changed = true;
        }
        if (_fastTicks && !fastTicksNeeded()) {
            _tickTimer.stop();
            _ticking = false;
            _fastTicks = false;
            if (pulsing) {
                // The fast ticks are done; the pulse goes on at its own pace
                _ticking = true;
                _tickTimer.start(method(:onTick), PULSE_MS, true);
            }
        }
        // While the voice plays the ticks only watch it: the screen is drawn when something on it
        // changes (the voice's states ask for it themselves) - not ten times a second over the
        // playing, which crackled now and then on long replies on the fēnix 8
        if (changed || _animating || pulsing || _voice == null) {
            WatchUi.requestUpdate();
        }
    }

    //! A small framed note in the middle for `ms`, or until dismissed when `ms` is 0
    private function showPopup(kind as PopupKind, text as String, ms as Number) as Void {
        popupKind = kind;
        popup = text;
        _popupUntil = ms > 0 ? System.getTimer() + ms : 0;
        if (ms > 0) {
            runTicks();
        }
        WatchUi.requestUpdate();
    }

    private function dismissPopup() as Void {
        _listenAfterNote = false;
        popup = "";
        _popupUntil = 0;
        updatePulse();
        WatchUi.requestUpdate();
    }
}
