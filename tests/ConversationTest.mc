// SPDX-License-Identifier: Apache-2.0
import Toybox.Application;
import Toybox.Communications;
import Toybox.Lang;
import Toybox.System;
import Toybox.Test;
import Toybox.WatchUi;

//! Unit tests of the logic (Run No Evil): fakes of the connection, the microphone and the speaker.
//! Built only with --unit-test (test.jungle), never in a device build.

(:test)
class FakeClient extends HaClient {

    var calls as Array<String> = [] as Array<String>;
    //! The callbacks of the requests not answered yet, oldest first
    var pending as Array<Method(result as Result) as Void> = [] as Array<Method(result as Result) as Void>;
    var lastChunk as Array = [];
    //! Each empty start's question: is it still wanted (asked before a timed-out one goes again)
    var startWanted as Array = [];
    var finals as Number = 0;  // chunks sent marked "final" (the user wants the command run)
    //! The empty starts at START, apart from the chunks: [session, textOnly] and their callbacks
    var starts as Array<Array> = [] as Array<Array>;
    var startAnswers as Array<Method(result as Result) as Void> = [] as Array<Method(result as Result) as Void>;

    function initialize() {
        HaClient.initialize("test");
    }

    function pair(info as Dictionary<Object, Object>, done as Method(result as Result) as Void) as Void {
        calls.add("pair");
        pending.add(done);
    }

    function pollPairing(pairId as String, done as Method(result as Result) as Void) as Void {
        calls.add("poll:" + pairId);
        pending.add(done);
    }

    function ping(done as Method(result as Result) as Void) as Void {
        calls.add("ping");
        pending.add(done);
    }

    function repair(done as Method(result as Result) as Void) as Void {
        calls.add("repair:" + Settings.key());
        pending.add(done);
    }

    function sendChunk(session as String, offset as Number, audio as ByteArray, textOnly as Boolean,
            final as Boolean, done as Method(result as Result) as Void, wanted as (Method() as Boolean) or Null) as Void {
        calls.add("chunk");
        lastChunk = [offset, audio.size(), textOnly, final];
        if (final) {
            finals++;
        }
        pending.add(done);
    }

    //! Closing the app: what is still on its way is dropped
    function cancelAll() as Void {
        calls.add("cancelAll");
    }

    function startCommand(session as String, textOnly as Boolean, done as Method(result as Result) as Void,
            wanted as (Method() as Boolean) or Null) as Void {
        starts.add([session, textOnly]);
        startAnswers.add(done);
        startWanted.add(wanted);
    }

    function cancel(session as String, done as Method(result as Result) as Void) as Void {
        calls.add("cancel");
        pending.add(done);
    }

    function reply(session as String, done as Method(result as Result) as Void) as Void {
        calls.add("reply");
        pending.add(done);
    }

    function audioPiece(session as String, offset as Number, done as Method(result as Result) as Void) as Void {
        calls.add("audio:" + offset);
        pending.add(done);
    }

    function last() as String {
        return calls[calls.size() - 1];
    }

    function answer(kind as ResultKind, code as Number, data as Dictionary or ByteArray or Null) as Void {
        var done = pending[0];
        pending = pending.slice(1, null);
        done.invoke(new Result(kind, code, data));
    }

    //! The newest request answered first (the cancel after a chunk still on its way)
    function answerLast(kind as ResultKind, code as Number, data as Dictionary or ByteArray or Null) as Void {
        var done = pending[pending.size() - 1];
        pending = pending.slice(0, pending.size() - 1);
        done.invoke(new Result(kind, code, data));
    }
}

(:test)
class FakeRecorder extends Recorder {

    var started as Boolean = false;
    //! What the microphone still holds when it is stopped (handed over on stop, as on the watch)
    var rest as ByteArray = []b;
    private var _onData as Method(data as ByteArray) as Void or Null;
    private var _onDone as Method(ok as Boolean) as Void or Null;
    //! false: the microphone does not report its end (the app falls back after a moment)
    var reportsDone as Boolean = true;

    function initialize() {
        Recorder.initialize();
    }

    //! true: the microphone does not start
    var fails as Boolean = false;

    function start(onData as Method(data as ByteArray) as Void, onDone as Method(ok as Boolean) as Void) as Boolean {
        if (fails) {
            return false;
        }
        started = true;
        _onData = onData;
        _onDone = onDone;
        return true;
    }

    //! As on the watch: what the microphone still holds comes after the stop, then its end
    function stop() as Void {
        var wasStarted = started;
        started = false;
        if (wasStarted && rest.size() > 0) {
            (_onData as Method(data as ByteArray) as Void).invoke(rest);
            rest = []b;
        }
        if (wasStarted && reportsDone) {
            (_onDone as Method(ok as Boolean) as Void).invoke(true);
        }
    }
}

(:test)
//! Closing on idle without closing the test run
class FakeIdleClose extends IdleClose {

    var exited as Boolean = false;

    function initialize(onWarning as Method() as Void) {
        IdleClose.initialize(onWarning);
    }

    function exit() as Void {
        exited = true;
    }
}

//! Stands for the view putting up "Exit?"
class ExitAsker {

    var asked as Number = 0;

    function initialize() {
    }

    function ask() as Void {
        asked++;
    }
}

class FakePlayer extends Player {

    //! Bytes handed to the player (started with, then added)
    var played as Number = 0;
    var started as Boolean = false;
    var finished as Boolean = false;
    //! Started with the whole voice (one source, not a stream)
    var whole as Boolean = false;
    var stopped as Boolean = false;
    var pos as Number = 0;
    var pauses as Number = 0;
    var resumes as Number = 0;
    var restarts as Number = 0;
    var detached as Boolean = false;
    private var _onDone as Method(ok as Boolean) as Void or Null;

    function initialize() {
        Player.initialize();
    }

    function start(data as ByteArray, volume as Number, whole as Boolean,
            onDone as Method(ok as Boolean) as Void) as Boolean {
        started = true;
        self.whole = whole;
        played = data.size();
        _onDone = onDone;
        return true;
    }

    function add(data as ByteArray) as Void {
        played += data.size();
    }

    function finish() as Void {
        finished = true;
    }

    function position() as Number {
        return pos;
    }

    function pause() as Void {
        pauses++;
    }

    function resume() as Void {
        resumes++;
    }

    function restart(data as ByteArray) as Void {
        restarts++;
        pos = 0;
    }

    function stop() as Void {
        stopped = true;
    }

    function detach() as Void {
        detached = true;
    }

    //! The player reports its end: played out (true) or failed
    function end(ok as Boolean) as Void {
        (_onDone as Method(ok as Boolean) as Void).invoke(ok);
    }
}

(:test)
module ConversationTests {

    // What the dev build keeps in the simulator (pairing with the house, settings): saved before
    // a test and put back after it, so a test run does not unpair the app
    const STORAGE_KEYS = ["key", "pairedUrl", "pairId", "pairCode", "pairUrl"];
    const PROPERTY_KEYS = ["houseUrl", "replyMode", "afterReply", "listenOnOpen", "idleExitS"];
    var saved as Array = [];

    function setUp(paired as Boolean) as Array {
        saved = [];
        for (var i = 0; i < STORAGE_KEYS.size(); i++) {
            saved.add(Application.Storage.getValue(STORAGE_KEYS[i]));
        }
        for (var i = 0; i < PROPERTY_KEYS.size(); i++) {
            saved.add(Application.Properties.getValue(PROPERTY_KEYS[i]));
        }
        Application.Properties.setValue("houseUrl", "https://home.example.org");
        Application.Properties.setValue("replyMode", 0);
        Application.Properties.setValue("afterReply", 0);
        Application.Properties.setValue("listenOnOpen", true);
        Settings.clearKey();
        Settings.clearPairingInProgress();
        if (paired) {
            Settings.setKey("k1");
        }
        var client = new FakeClient();
        var recorder = new FakeRecorder();
        var player = new FakePlayer();
        return [new Conversation(client, recorder, player), client, recorder, player];
    }

    //! Open the app and let Home Assistant accept the key at once
    function open(c as Conversation, client as FakeClient) as Void {
        c.startOnce();
        client.answer(RESULT_OK, 200, {});
    }

    //! The tests share the simulator's app storage with the dev build: put back what was there
    function tearDown(c as Conversation) as Void {
        c.shutdown();
        for (var i = 0; i < STORAGE_KEYS.size(); i++) {
            var value = saved[i];
            if (value == null) {
                Application.Storage.deleteValue(STORAGE_KEYS[i]);
            } else {
                Application.Storage.setValue(STORAGE_KEYS[i], value as Application.PropertyValueType);
            }
        }
        for (var i = 0; i < PROPERTY_KEYS.size(); i++) {
            var value = saved[STORAGE_KEYS.size() + i];
            if (value != null) {
                Application.Properties.setValue(PROPERTY_KEYS[i], value as Application.PropertyValueType);
            }
        }
    }
}

(:test)
function pairingShowsTheCodeAndStoresTheKey(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(false);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    c.startOnce();
    c.onKeyReread();  // no key at the second read either
    Test.assertEqual(c.state, STATE_PAIRING);
    Test.assertEqual(client.calls[0], "pair");
    client.answer(RESULT_OK, 200, { "pair_id" => "p1", "code" => "482913" });
    Test.assertEqual(c.pairing.code, "482913");
    c.pairing.poll();
    client.answer(RESULT_OK, 200, { "state" => "pending" });
    Test.assertEqual(c.state, STATE_PAIRING);
    c.pairing.poll();
    client.answer(RESULT_OK, 200, { "state" => "paired", "key" => "secret-key-from-home-assistant" });
    Test.assertEqual(c.state, STATE_IDLE);
    Test.assertEqual(Settings.key(), "secret-key-from-home-assistant");
    // The proof for Home Assistant: the first request signed with the new key
    Test.assertEqual(client.calls[client.calls.size() - 1], "ping");
    Test.assert(Settings.pairingInProgress() == null);
    Test.assertEqual(c.popup, Settings.text(Rez.Strings.PairDone));
    Test.assert(c.isEmpty() && c.pulsing);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function aLostConnectionKeepsThePairingCode(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(false);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    c.startOnce();
    c.onKeyReread();  // no key at the second read either
    client.answer(RESULT_OK, 200, { "pair_id" => "p1", "code" => "482913" });
    c.pairing.poll();
    client.answer(RESULT_NO_PHONE, -104, null);
    Test.assertEqual(c.pairing.code, "482913");
    // The owner confirmed meanwhile: the next poll still gets the key
    c.pairing.poll();
    Test.assertEqual(client.calls[client.calls.size() - 1], "poll:p1");
    client.answer(RESULT_OK, 200, { "state" => "paired", "key" => "secret-key-from-home-assistant" });
    Test.assertEqual(c.state, STATE_IDLE);
    ConversationTests.tearDown(c);
    // An expired pairing starts over
    t = ConversationTests.setUp(false);
    c = t[0] as Conversation;
    client = t[1] as FakeClient;
    c.startOnce();
    c.onKeyReread();
    client.answer(RESULT_OK, 200, { "pair_id" => "p1", "code" => "482913" });
    c.pairing.poll();
    client.answer(RESULT_EXPIRED, 410, null);
    Test.assertEqual(c.pairing.code, "");
    Test.assertEqual(client.calls[client.calls.size() - 1], "pair");
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function pairingWaitsForAddWatchInHomeAssistant(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(false);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    c.startOnce();
    c.onKeyReread();  // no key at the second read either
    client.answer(RESULT_PAIRING_CLOSED, 403, { "error" => "pairing_closed" });
    Test.assertEqual(c.state, STATE_PAIRING);
    Test.assertEqual(c.pairing.notice, Settings.text(Rez.Strings.PairOpenInHa));
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function noAddressAsksForTheSetting(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(false);
    Application.Properties.setValue("houseUrl", "");
    var c = t[0] as Conversation;
    c.startOnce();
    c.onKeyReread();  // no key at the second read either
    Test.assertEqual(c.pairing.notice, Settings.text(Rez.Strings.PairNoAddress));
    Test.assertEqual((t[1] as FakeClient).calls.size(), 0);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function aCommandFromAudioToTheSpokenReply(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    var player = t[3] as FakePlayer;
    ConversationTests.open(c, client);
    Test.assertEqual(c.state, STATE_LISTENING);
    Test.assert((t[2] as FakeRecorder).started);
    c.onAudioData([1, 2, 3]b);
    Test.assertEqual(client.lastChunk[0], 0);
    client.answer(RESULT_OK, 200, { "state" => "listening", "speech" => true });
    c.onAudioData([4, 5]b);
    Test.assertEqual(client.lastChunk[0], 3);
    client.answer(RESULT_OK, 200, { "state" => "heard", "heard" => "Która jest godzina?" });
    Test.assertEqual(c.heard, "Która jest godzina?");
    Test.assertEqual(c.state, STATE_SENDING);
    client.answer(RESULT_OK, 200, { "state" => "waiting" });
    Test.assertEqual(client.calls[client.calls.size() - 1], "reply");
    client.answer(RESULT_OK, 200, { "reply" => "Jest 21:37.", "audio" => true });
    Test.assertEqual(c.reply, "Jest 21:37.");
    Test.assertEqual(client.last(), "audio:0");
    // A short reply: the whole voice in one piece, played at once
    var voice = VoiceTests.pages(0, [0, 0, 1000, 2000] as Array<Number>, true);
    client.answer(RESULT_OK, 200, voice);
    Test.assertEqual(player.played, voice.size());
    Test.assert(player.whole);
    Test.assertEqual(c.state, STATE_PLAYING);
    player.end(true);
    Test.assertEqual(c.state, STATE_IDLE);
    Test.assertEqual(c.popup, "");
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function startEndsTheCommandWithFinal(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    c.onAudioData([1, 2, 3]b);
    client.answer(RESULT_OK, 200, { "state" => "listening", "speech" => true });
    c.onSelect();
    Test.assertEqual(c.state, STATE_RECOGNIZING);
    Test.assertEqual(client.lastChunk[3], true);
    client.answer(RESULT_OK, 200, { "state" => "heard", "heard" => "x" });
    Test.assertEqual(c.state, STATE_SENDING);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function textOnlyAsksNoAudio(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(true);
    Settings.setTextOnly(true);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    c.onAudioData([1]b);
    Test.assertEqual(client.lastChunk[2], true);
    client.answer(RESULT_OK, 200, { "state" => "heard", "heard" => "x" });
    client.answer(RESULT_OK, 200, { "reply" => "y", "audio" => true });
    Test.assertEqual(client.calls.indexOf("audio:0"), -1);
    Test.assertEqual(c.state, STATE_IDLE);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function aRejectedKeyPairsAgain(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    c.onAudioData([1]b);
    client.answer(RESULT_UNAUTHORIZED, 401, { "error" => "unauthorized" });
    Test.assertEqual(c.state, STATE_PAIRING);
    Test.assert(Settings.key() == null);
    Test.assertEqual(client.calls[client.calls.size() - 1], "pair");
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function pairAgainTellsHomeAssistantThenShowsACode(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    Test.assert(c.canPairAgain());
    // Asked under the YES / NO (it covers the app), answered yes: the pairing's long limit, not the
    // idle time of the setting
    c.onCovered();
    c.pairAgain();
    c.onUncovered();
    Test.assert(!c.idle.armed);
    // Told with the key, before the key goes
    Test.assert(client.calls.indexOf("repair:k1") >= 0);
    Test.assertEqual(client.calls[client.calls.size() - 1], "pair");
    Test.assertEqual(c.state, STATE_PAIRING);
    Test.assert(Settings.key() == null);
    Test.assert(!c.canPairAgain());
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function textOnlyFromTheMenuShowsNoPopup(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    ConversationTests.open(c, t[1] as FakeClient);
    c.setTextOnly(true);
    Test.assert(Settings.textOnly());
    Test.assertEqual(c.popup, "");
    c.setTextOnly(false);
    Test.assert(!Settings.textOnly());
    Test.assertEqual(c.popup, "");
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function theMenuStopsTheIdleTimeUntilTheAppShowsAgain(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(true);
    Application.Properties.setValue("listenOnOpen", false);
    var c = t[0] as Conversation;
    ConversationTests.open(c, t[1] as FakeClient);
    Test.assert(c.idle.armed);
    c.onCovered();
    Test.assert(!c.idle.armed);
    Test.assertEqual(c.idle.countdown, 0);
    c.onUncovered();
    Test.assert(c.idle.armed);
    // Covered while nothing counted (a command running): nothing starts afterwards
    c.idle.stop();
    c.onCovered();
    c.onUncovered();
    Test.assert(!c.idle.armed);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function theMenuEndsListeningQuietly(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    var recorder = t[2] as FakeRecorder;
    ConversationTests.open(c, t[1] as FakeClient);
    Test.assertEqual(c.state, STATE_LISTENING);
    c.onCovered();
    Test.assertEqual(c.state, STATE_IDLE);
    Test.assert(!recorder.started);
    Test.assertEqual(c.popup, "");
    Test.assert(!c.idle.armed);
    c.onUncovered();
    Test.assert(c.idle.armed);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function nothingStartsListeningUnderTheMenu(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    c.startOnce();
    Test.assertEqual(c.state, STATE_CONNECTING);
    c.onCovered();
    client.answer(RESULT_OK, 200, {});
    Test.assertEqual(c.state, STATE_IDLE);
    Test.assert(!(t[2] as FakeRecorder).started);
    Test.assert(!c.idle.armed);
    c.onUncovered();
    Test.assert(c.idle.armed);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function pairingHasNoIdleTime(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(false);
    var c = t[0] as Conversation;
    c.startOnce();
    c.onKeyReread();  // no key at the second read either
    Test.assertEqual(c.state, STATE_PAIRING);
    Test.assert(!c.idle.armed);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function aKeptPairingCollectsTheKeyAfterTheAppOpensAgain(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(false);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    c.startOnce();
    c.onKeyReread();  // no key at the second read either
    client.answer(RESULT_OK, 200, { "pair_id" => "p1", "code" => "482913" });
    // The app closes (BACK); the code is typed in Home Assistant; the app opens again
    c.shutdown();
    var client2 = new FakeClient();
    var c2 = new Conversation(client2, new FakeRecorder(), new FakePlayer());
    c2.startOnce();
    c2.onKeyReread();
    Test.assertEqual(client2.calls[0], "poll:p1");
    Test.assertEqual(c2.pairing.code, "482913");
    client2.answer(RESULT_OK, 200, { "state" => "paired", "key" => "secret-key-from-home-assistant" });
    Test.assertEqual(Settings.key(), "secret-key-from-home-assistant");
    Test.assertEqual(client2.calls[client2.calls.size() - 1], "ping");
    ConversationTests.tearDown(c2);
    return true;
}

(:test)
function aKeptPairingThatEndedStartsANewOne(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(false);
    Settings.setPairingInProgress("old", "111111");
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    c.startOnce();
    c.onKeyReread();  // no key at the second read either
    Test.assertEqual(client.calls[0], "poll:old");
    client.answer(RESULT_EXPIRED, 410, null);
    Test.assert(Settings.pairingInProgress() == null);
    Test.assertEqual(client.calls[client.calls.size() - 1], "pair");
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function nothingAsksTheHouseInTheBackground(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(false);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    c.startOnce();
    c.onKeyReread();  // no key at the second read either
    client.answer(RESULT_OK, 200, { "pair_id" => "p1", "code" => "482913" });
    c.onBackground();
    var before = client.calls.size();
    c.pairing.poll();
    Test.assertEqual(client.calls.size(), before);
    // Back: the same pairing goes on
    c.onForeground();
    Test.assertEqual(client.calls[client.calls.size() - 1], "poll:p1");
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function theBackgroundEndsListeningQuietly(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    ConversationTests.open(c, t[1] as FakeClient);
    Test.assertEqual(c.state, STATE_LISTENING);
    c.onBackground();
    Test.assertEqual(c.state, STATE_IDLE);
    Test.assertEqual(c.popup, "");
    // The idle time runs on in the background: the app closes there too
    Test.assert(c.idle.armed);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function anUnpairedWatchHasNoPairAgain(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(false);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    c.startOnce();
    c.onKeyReread();  // no key at the second read either
    Test.assert(!c.canPairAgain());
    c.pairAgain();
    Test.assertEqual(client.calls.indexOf("repair:null"), -1);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
class ResultBox {
    var kind as ResultKind? = null;

    function initialize() {
    }

    function done(result as Result) as Void {
        kind = result.kind;
    }
}

(:test)
function anHttpAddressSendsNothing(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(true);
    Application.Properties.setValue("houseUrl", "http://home.example.org");
    var box = new ResultBox();
    new HaClient("test").ping(box.method(:done));
    Test.assertEqual(box.kind, RESULT_HTTPS);
    ConversationTests.tearDown(t[0] as Conversation);
    return true;
}

(:test)
function aRemovedWatchPairsWithoutListening(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    c.startOnce();
    Test.assertEqual(c.state, STATE_CONNECTING);
    Test.assert(!c.shown.revealed);
    client.answer(RESULT_UNAUTHORIZED, 401, { "error" => "unauthorized" });
    Test.assertEqual(c.state, STATE_PAIRING);
    Test.assert(!(t[2] as FakeRecorder).started);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function aKeyRevokedWhileThinkingOrBeforeTheVoicePairs(logger as Test.Logger) as Boolean {
    // Revoked while the agent thinks: the reply poll is refused
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    c.onAudioData([1]b);
    client.answer(RESULT_OK, 200, { "state" => "heard", "heard" => "a" });
    client.answer(RESULT_UNAUTHORIZED, 401, null);
    Test.assertEqual(c.state, STATE_PAIRING);
    ConversationTests.tearDown(c);
    // Revoked after the reply text, before its audio
    t = ConversationTests.setUp(true);
    c = t[0] as Conversation;
    client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    c.onAudioData([1]b);
    client.answer(RESULT_OK, 200, { "state" => "heard", "heard" => "a" });
    client.answer(RESULT_OK, 200, { "reply" => "b", "audio" => true });
    client.answer(RESULT_UNAUTHORIZED, 401, null);
    Test.assertEqual(c.state, STATE_PAIRING);
    Test.assertEqual((t[3] as FakePlayer).played, 0);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function pairingAgainClearsTheConversation(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    c.onAudioData([1]b);
    client.answer(RESULT_OK, 200, { "state" => "heard", "heard" => "a" });
    client.answer(RESULT_OK, 200, { "reply" => "b", "audio" => false });
    c.onSelect();
    Test.assertEqual(c.history.size(), 1);
    // The watch removed in Home Assistant: refused, paired again
    c.onAudioData([1]b);
    client.answer(RESULT_UNAUTHORIZED, 401, null);
    client.answer(RESULT_OK, 200, { "pair_id" => "p1", "code" => "482913" });
    c.pairing.poll();
    client.answer(RESULT_OK, 200, { "state" => "paired", "key" => "second-key-from-home-assistant" });
    Test.assert(c.isEmpty());
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function nothingHeardIsANoteNotAFailure(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    c.onAudioData([1]b);
    client.answer(RESULT_OK, 200, { "state" => "nothing" });
    Test.assertEqual(c.state, STATE_IDLE);
    Test.assertEqual(c.popup, Settings.text(Rez.Strings.NotHeard));
    Test.assertEqual(c.pairing.notice, "");
    Test.assert(c.waitingForStart() && c.pulsing);
    // BACK closes only the popup, the app stays
    Test.assert(c.onBack());
    Test.assertEqual(c.popup, "");
    // One connection error after it still asks again (the note did not count as a failure)
    c.onSelect();
    c.onAudioData([1]b);
    client.answer(RESULT_NO_PHONE, -104, null);
    Test.assertEqual(c.error, Settings.text(Rez.Strings.ErrNoPhone));
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function startDismissesThePopupAndListens(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    c.onAudioData([1]b);
    client.answer(RESULT_OK, 200, { "state" => "nothing" });
    Test.assert(c.popup.length() > 0);
    c.onSelect();
    Test.assertEqual(c.popup, "");
    Test.assertEqual(c.state, STATE_LISTENING);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function exitQuestionYesClosesNoStays(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(true);
    Application.Properties.setValue("listenOnOpen", false);
    var c = t[0] as Conversation;
    var idle = new FakeIdleClose(c.method(:onIdleWarning));
    c.idle = idle;
    var asker = new ExitAsker();
    c.onAskExit = asker.method(:ask);
    c.startOnce();
    // The countdown asks the watch's own question
    idle.onWarning();
    Test.assertEqual(asker.asked, 1);
    Test.assert(c.askingExit());
    Test.assertEqual(c.idle.countdown, IDLE_COUNTDOWN_MS / 1000);
    // No: the app stays, the idle time starts again
    c.answerExit(false);
    Test.assert(!c.askingExit());
    Test.assertEqual(c.idle.countdown, 0);
    Test.assert(!idle.exited);
    // The question gone without an answer (the view shows again): as no
    idle.onWarning();
    c.onExitQuestionGone();
    Test.assert(!c.askingExit());
    Test.assert(!idle.exited);
    // Yes: the app closes now
    idle.onWarning();
    c.answerExit(true);
    Test.assert(idle.exited);
    // No answer: the countdown closes it at 0
    var idle2 = new FakeIdleClose(c.method(:onIdleWarning));
    c.idle = idle2;
    idle2.arm(30000);
    idle2.onWarning();
    for (var i = 0; i < IDLE_COUNTDOWN_MS / 1000; i++) {
        idle2.onCountdown();
    }
    Test.assert(idle2.exited);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function exitQuestionSaysTheCountdownsSeconds(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    var text = c.exitQuestion();
    Test.assert(text.find((IDLE_COUNTDOWN_MS / 1000).toString() + " s") != null);
    Test.assert(text.find("\n") != null);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function aStoredFifteenSecondsIdleCountsAsThirty(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    Application.Properties.setValue("idleExitS", 15);
    Test.assertEqual(Settings.idleExitMs(), 30000);
    c.startOnce();
    Test.assertEqual(Application.Properties.getValue("idleExitS"), 30);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function anEmptyIdleScreenPulsesUntilStart(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(true);
    Application.Properties.setValue("listenOnOpen", false);
    var c = t[0] as Conversation;
    c.startOnce();
    Test.assert(c.isEmpty());
    Test.assert(c.pulsing);
    c.onSelect();
    Test.assert(!c.pulsing);
    Test.assertEqual(c.state, STATE_LISTENING);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function theStartArcBlinksByTheClockNotByTicks(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(true);
    Application.Properties.setValue("listenOnOpen", false);
    var c = t[0] as Conversation;
    c.startOnce();
    var t0 = System.getTimer();
    Test.assert(c.pulsing && c.pulseOn);
    // Fast ticks in between do not switch it
    c.stepPulse(t0 + 100);
    c.stepPulse(t0 + 200);
    Test.assert(c.pulseOn);
    c.stepPulse(t0 + 1000);
    Test.assert(!c.pulseOn);
    c.stepPulse(t0 + 1100);
    Test.assert(!c.pulseOn);
    c.stepPulse(t0 + 1800);
    Test.assert(c.pulseOn);
    // Not pulsing: the arc is on
    c.stepPulse(t0 + 2600);
    Test.assert(!c.pulseOn);
    c.onSelect();
    c.stepPulse(t0 + 2700);
    Test.assert(!c.pulsing && c.pulseOn);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function errorsInARowKeepTheAppOpen(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    c.onAudioData([1]b);
    client.answer(RESULT_NO_PHONE, -104, null);
    c.onSelect();
    c.onAudioData([1]b);
    client.answer(RESULT_NO_PHONE, -104, null);
    Test.assertEqual(c.error, Settings.text(Rez.Strings.ErrNoPhone));
    Test.assertEqual(c.errorHint, Settings.text(Rez.Strings.StartToRetry));
    // START still tries again
    c.onSelect();
    Test.assertEqual(c.state, STATE_LISTENING);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function historyKeepsTheEarlierExchange(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    c.onAudioData([1]b);
    client.answer(RESULT_OK, 200, { "state" => "heard", "heard" => "a" });
    client.answer(RESULT_OK, 200, { "reply" => "b", "audio" => false });
    c.onSelect();
    Test.assertEqual(c.history.size(), 1);
    Test.assertEqual(c.history[0].command, "a");
    Test.assertEqual(c.history[0].reply, "b");
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function protocolErrorsAreClassified(logger as Test.Logger) as Boolean {
    Test.assertEqual(HaClient.classify(200, null), RESULT_OK);
    Test.assertEqual(HaClient.classify(401, null), RESULT_UNAUTHORIZED);
    Test.assertEqual(HaClient.classify(426, null), RESULT_UPDATE_APP);
    Test.assertEqual(HaClient.classify(501, null), RESULT_UPDATE_INTEGRATION);
    Test.assertEqual(HaClient.classify(424, null), RESULT_STT_FAILED);
    Test.assertEqual(HaClient.classify(503, null), RESULT_NOT_READY);
    Test.assertEqual(HaClient.classify(500, null), RESULT_SERVER);
    Test.assertEqual(HaClient.classify(-1001, null), RESULT_HTTPS);
    Test.assertEqual(HaClient.classify(-104, null), RESULT_NO_PHONE);
    return true;
}

(:test)
function aTapDoesNotStartOnlyTheStartButtonDoes(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(true);
    Application.Properties.setValue("listenOnOpen", false);
    var c = t[0] as Conversation;
    var delegate = new AssistDelegate(c, new Scroller());
    c.startOnce();
    // A tap on the screen arrives as a select without a key pressed before it
    delegate.onSelect();
    Test.assertEqual(c.state, STATE_IDLE);
    // START: the key press comes first, then the select
    delegate.onKeyPressed(new WatchUi.KeyEvent(WatchUi.KEY_ENTER, WatchUi.PRESS_TYPE_DOWN));
    delegate.onSelect();
    Test.assertEqual(c.state, STATE_LISTENING);
    ConversationTests.tearDown(c);
    return true;
}

//! Hold UP and the action menu bar (Venu 4, no hold UP) open the same menu, the same way: opened while
//! listening, the listening ends quietly
(:test)
function bothWaysIntoTheMenuEndTheListeningAlike(logger as Test.Logger) as Boolean {
    var ways = [:onMenu, :onActionMenu];
    for (var i = 0; i < ways.size(); i++) {
        var t = ConversationTests.setUp(true);
        Application.Properties.setValue("listenOnOpen", false);
        var c = t[0] as Conversation;
        var delegate = new AssistDelegate(c, new Scroller());
        c.startOnce();
        delegate.onKeyPressed(new WatchUi.KeyEvent(WatchUi.KEY_ENTER, WatchUi.PRESS_TYPE_DOWN));
        delegate.onSelect();
        Test.assertEqual(c.state, STATE_LISTENING);
        Test.assert((delegate.method(ways[i]) as Method() as Boolean).invoke());
        Test.assertEqual(c.state, STATE_IDLE);
        Test.assert(c.menuOpen());
        WatchUi.popView(WatchUi.SLIDE_IMMEDIATE);
        ConversationTests.tearDown(c);
    }
    return true;
}

(:test)
function aTapRightAfterUpOrDownIsNotStart(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(true);
    Application.Properties.setValue("listenOnOpen", false);
    var c = t[0] as Conversation;
    var delegate = new AssistDelegate(c, new Scroller());
    c.startOnce();
    // UP or DOWN pressed, then a tap within the window: the tap is a tap, not START - only START's own
    // press makes a select START ("final" goes only from START)
    delegate.onKeyPressed(new WatchUi.KeyEvent(WatchUi.KEY_UP, WatchUi.PRESS_TYPE_DOWN));
    delegate.onSelect();
    Test.assertEqual(c.state, STATE_IDLE);
    delegate.onKeyPressed(new WatchUi.KeyEvent(WatchUi.KEY_DOWN, WatchUi.PRESS_TYPE_DOWN));
    delegate.onSelect();
    Test.assertEqual(c.state, STATE_IDLE);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function theScrollerGlidesAndStopsAtTheEnd(logger as Test.Logger) as Boolean {
    var s = new Scroller();
    s.lineHeight = 20;
    s.lines(2);
    Test.assertEqual(s.scroll, -40);
    s.drag(15);
    Test.assertEqual(s.scroll, -25);
    // A glide moves on and slows down
    s.glide(1000.0);
    var now = System.getTimer();
    Test.assert(s.advance(now + 100));
    Test.assert(s.scroll > -25);
    Test.assert(s.gliding());
    // The end of the conversation stops it where the conversation allows
    s.limitTo(30);
    Test.assertEqual(s.scroll, 30);
    Test.assert(!s.gliding());
    // A slow glide stops by itself
    s.glide(30.0);
    Test.assert(!s.advance(System.getTimer() + 100));
    s.reset();
    Test.assertEqual(s.scroll, 0);
    return true;
}

(:test)
function theRestOfTheRecordingStaysOnTheWatchAfterHeard(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    var recorder = t[2] as FakeRecorder;
    ConversationTests.open(c, client);
    c.onAudioData([1, 2, 3]b);
    recorder.rest = [4, 5, 6, 7]b;
    client.answer(RESULT_OK, 200, { "state" => "heard", "heard" => "a" });
    Test.assertEqual(c.state, STATE_SENDING);
    // Only the reply poll went out after "heard", no chunk with the rest
    Test.assertEqual(client.calls[client.calls.size() - 1], "reply");
    Test.assertEqual(client.calls.indexOf("chunk"), client.calls.size() - 2);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function twoChunksTravelAtOnceAndFinalDoesNotWaitForThem(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    c.onAudioData([1, 2]b);
    c.onAudioData([3, 4]b);
    Test.assertEqual(client.pending.size(), 2);
    Test.assertEqual(client.lastChunk[0], 2);
    // A third waits for one of them
    c.onAudioData([5]b);
    Test.assertEqual(client.pending.size(), 2);
    // START: "final" takes the rest at once, past the two on the way (protocol 4)
    c.onSelect();
    Test.assertEqual(c.state, STATE_RECOGNIZING);
    Test.assertEqual(client.pending.size(), 3);
    // Arrays compare by reference in Monkey C: field by field
    Test.assertEqual(client.lastChunk[0], 4);
    Test.assertEqual(client.lastChunk[1], 1);
    Test.assertEqual(client.lastChunk[3], true);
    // The answers to the earlier chunks send no second "final"
    client.answer(RESULT_OK, 200, { "state" => "listening", "speech" => true });
    client.answer(RESULT_OK, 200, { "state" => "listening", "speech" => true });
    Test.assertEqual(client.pending.size(), 1);
    Test.assertEqual(client.calls.size(), 4);  // ping, two chunks, final
    client.answer(RESULT_OK, 200, { "state" => "heard", "heard" => "a" });
    Test.assertEqual(c.state, STATE_SENDING);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function aChunkLostAfterFinalIsSentAgain(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    c.onAudioData([1, 2]b);
    c.onSelect();
    Test.assertEqual(client.pending.size(), 2);
    Test.assertEqual(client.lastChunk[3], true);
    // The chunk before "final" is lost on the way: it goes again, "final" stays on its way
    client.answer(RESULT_TIMEOUT, -2, null);
    Test.assertEqual(client.calls[client.calls.size() - 1], "chunk");
    Test.assertEqual(client.lastChunk[0], 0);
    Test.assertEqual(client.lastChunk[3], false);
    Test.assertEqual(client.pending.size(), 2);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function scrollingRestartsTheIdleTime(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(true);
    Application.Properties.setValue("listenOnOpen", false);
    var c = t[0] as Conversation;
    c.startOnce();
    c.idle.armedAt = 0;
    Test.assert(!c.onScrollInput());
    Test.assert(c.idle.armedAt > 0);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function onlyATimeoutIsSentAgainAndOnce(logger as Test.Logger) as Boolean {
    Test.assert(PendingRequest.shouldRetry(Communications.NETWORK_REQUEST_TIMED_OUT, 1));
    Test.assert(!PendingRequest.shouldRetry(Communications.NETWORK_REQUEST_TIMED_OUT, 0));
    Test.assert(!PendingRequest.shouldRetry(Communications.BLE_CONNECTION_UNAVAILABLE, 1));
    Test.assert(!PendingRequest.shouldRetry(401, 1));
    return true;
}

(:test)
function theVoiceIsAskedForAgainWhileItIsMade(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    c.onAudioData([1]b);
    client.answer(RESULT_OK, 200, { "state" => "heard", "heard" => "a" });
    client.answer(RESULT_OK, 200, { "reply" => "b", "audio" => true });
    client.answer(RESULT_WAITING, 202, null);
    Test.assertEqual(client.last(), "audio:0");
    Test.assertEqual(c.state, STATE_LOADING_VOICE);
    client.answer(RESULT_OK, 200, VoiceTests.pages(0, [0, 0, 1000] as Array<Number>, true));
    Test.assertEqual(c.state, STATE_PLAYING);
    Test.assertEqual(HaClient.classify(202, null), RESULT_WAITING);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function aLostChunkIsSentAgain(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    c.onAudioData([1, 2]b);
    // Lost on the phone (code 0): the same chunk again, the command goes on
    client.answer(HaClient.classify(0, null), 0, null);
    Test.assertEqual(c.state, STATE_LISTENING);
    Test.assertEqual(client.lastChunk[0], 0);
    Test.assertEqual(client.lastChunk[1], 2);
    client.answer(RESULT_OK, 200, { "state" => "heard", "heard" => "a" });
    Test.assertEqual(c.state, STATE_SENDING);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function aChunkLostThreeTimesIsAConnectionError(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    c.onAudioData([1]b);
    client.answer(HaClient.classify(0, null), 0, null);
    client.answer(RESULT_TIMEOUT, -300, null);
    Test.assertEqual(c.state, STATE_LISTENING);
    client.answer(HaClient.classify(0, null), 0, null);
    Test.assertEqual(c.state, STATE_ERROR);
    Test.assertEqual(c.error, Lang.format(Settings.text(Rez.Strings.ErrConnection), [0]));
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function aChunkWithoutAnAnswerIsSentAgainAndItsLateAnswerIgnored(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    c.onAudioData([1, 2, 3]b);
    var chunks = client.calls.size();
    c.checkChunks(System.getTimer() + 5000);
    Test.assertEqual(client.calls.size(), chunks);
    // No answer for more than 10 s: counted as lost, the same chunk again
    c.checkChunks(System.getTimer() + 11000);
    Test.assertEqual(client.calls.size(), chunks + 1);
    Test.assertEqual(client.lastChunk[0], 0);
    // The first try answers late: ignored; the new try's answer counts
    client.answer(RESULT_OK, 200, { "state" => "nothing" });
    Test.assertEqual(c.state, STATE_LISTENING);
    client.answer(RESULT_OK, 200, { "state" => "heard", "heard" => "a" });
    Test.assertEqual(c.state, STATE_SENDING);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function startSendsFinalWithTheLastWords(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    var recorder = t[2] as FakeRecorder;
    ConversationTests.open(c, client);
    c.onAudioData([1, 2]b);
    client.answer(RESULT_OK, 200, { "state" => "listening", "speech" => true });
    // START while the microphone still holds the last word
    recorder.rest = [3, 4, 5]b;
    c.onSelect();
    Test.assertEqual(c.state, STATE_RECOGNIZING);
    // The rest went on its way first; "final" follows once nothing else is on the way
    client.answer(RESULT_OK, 200, { "state" => "listening", "speech" => true });
    Test.assertEqual(client.lastChunk[3], true);
    var sent = client.lastChunk[0] + client.lastChunk[1];
    Test.assertEqual(sent, 5);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function finalGoesEvenWhenTheMicrophoneDoesNotReportItsEnd(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    var recorder = t[2] as FakeRecorder;
    ConversationTests.open(c, client);
    c.onAudioData([1]b);
    client.answer(RESULT_OK, 200, { "state" => "listening", "speech" => true });
    recorder.reportsDone = false;
    var calls = client.calls.size();
    c.onSelect();
    Test.assertEqual(client.calls.size(), calls);
    // After REST_WAIT_MS (the timer, called here)
    c.sendFinal();
    Test.assertEqual(client.lastChunk[3], true);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function loadingVoiceOnlyWhenTheVoiceComes(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    c.onAudioData([1]b);
    client.answer(RESULT_OK, 200, { "state" => "heard", "heard" => "a" });
    Test.assertEqual(c.state, STATE_SENDING);
    client.answer(RESULT_OK, 200, { "reply" => "b", "audio" => true });
    Test.assertEqual(c.state, STATE_LOADING_VOICE);
    // START while the voice is on its way: the next command
    c.onSelect();
    Test.assertEqual(c.state, STATE_LISTENING);
    // The voice of the earlier reply answers late: ignored
    client.answer(RESULT_OK, 200, [9]b);
    Test.assertEqual(c.state, STATE_LISTENING);
    // No audio from Home Assistant: straight to idle, no "loading voice"
    c.onAudioData([1]b);
    client.answer(RESULT_OK, 200, { "state" => "heard", "heard" => "c" });
    client.answer(RESULT_OK, 200, { "reply" => "d", "audio" => false });
    Test.assertEqual(c.state, STATE_IDLE);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function anErrorSaysWhetherStartHelps(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    c.onAudioData([1]b);
    client.answer(RESULT_NO_PHONE, -104, null);
    Test.assertEqual(c.errorHint, Settings.text(Rez.Strings.StartToRetry));
    ConversationTests.tearDown(c);
    t = ConversationTests.setUp(true);
    c = t[0] as Conversation;
    client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    c.onAudioData([1]b);
    client.answer(RESULT_UPDATE_INTEGRATION, 501, null);
    Test.assertEqual(c.error, Settings.text(Rez.Strings.ErrUpdateIntegration));
    Test.assertEqual(c.errorHint, "");
    // To be fixed elsewhere: no blinking arc, and START does nothing
    Test.assert(!c.canRetry && !c.waitingForStart());
    c.onSelect();
    Test.assertEqual(c.state, STATE_ERROR);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function speechToTextFailingIsWorthAnotherTry(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    c.onAudioData([1]b);
    client.answer(RESULT_STT_FAILED, 424, null);
    Test.assertEqual(c.error, Settings.text(Rez.Strings.ErrSttFailed));
    Test.assertEqual(c.errorHint, Settings.text(Rez.Strings.StartToRetry));
    Test.assert(c.canRetry && c.waitingForStart());
    c.onSelect();
    Test.assertEqual(c.state, STATE_LISTENING);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function anAddressSetWhilePairingStartsPairingAgain(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(false);
    Application.Properties.setValue("houseUrl", "");
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    c.startOnce();
    c.onKeyReread();
    Test.assertEqual(c.state, STATE_PAIRING);
    Test.assertEqual(c.pairing.notice, Settings.text(Rez.Strings.PairNoAddress));
    Test.assertEqual(client.calls.size(), 0);
    // The address typed in the Connect IQ app: pairing goes on without START
    Application.Properties.setValue("houseUrl", "https://house.example");
    c.onSettingsChanged();
    Test.assertEqual(c.pairing.notice, Settings.text(Rez.Strings.PairOpenInHa));
    Test.assertEqual(client.calls[0], "pair");
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function theHttpsStartOfTheAddressIsNoAddressYet(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(false);
    Application.Properties.setValue("houseUrl", "https://");
    var c = t[0] as Conversation;
    c.startOnce();
    c.onKeyReread();  // no key at the second read either
    Test.assertEqual(c.pairing.notice, Settings.text(Rez.Strings.PairNoAddress));
    Test.assertEqual((t[1] as FakeClient).calls.size(), 0);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function aKeyFoundAtTheSecondReadStartsAsUsual(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(false);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    c.startOnce();
    // Nothing yet: no pairing, no request, nothing on screen
    Test.assertEqual(c.state, STATE_CONNECTING);
    Test.assert(!c.shown.revealed);
    Test.assertEqual(client.calls.size(), 0);
    Settings.setKey("k1");
    c.onKeyReread();
    Test.assertEqual(c.state, STATE_CONNECTING);
    Test.assertEqual(client.calls[0], "ping");
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function noKeyAtTheSecondReadPairs(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(false);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    c.startOnce();
    Test.assertEqual(client.calls.size(), 0);
    c.onKeyReread();
    Test.assertEqual(c.state, STATE_PAIRING);
    Test.assertEqual(client.calls[0], "pair");
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function recognizingStopsListeningAndTheTextFollows(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    var recorder = t[2] as FakeRecorder;
    ConversationTests.open(c, client);
    c.onAudioData([1, 2]b);
    c.onAudioData([3, 4]b);
    Test.assertEqual(client.pending.size(), 2);
    // The VAD ended the command: one request waits for the text, the other says so at once
    client.answer(RESULT_OK, 200, { "state" => "recognizing" });
    Test.assertEqual(c.state, STATE_RECOGNIZING);
    Test.assert(!recorder.started);
    Test.assertEqual(client.pending.size(), 1);
    // What the microphone still hands over is not sent
    c.onAudioData([5]b);
    Test.assertEqual(client.pending.size(), 1);
    client.answer(RESULT_OK, 200, { "state" => "heard", "heard" => "a" });
    Test.assertEqual(c.state, STATE_SENDING);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function recognizingThenNoTextAsksAgainWithFinal(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    c.onAudioData([1, 2]b);
    c.onAudioData([3, 4]b);
    client.answer(RESULT_OK, 200, { "state" => "recognizing" });
    // The one waiting ran out of time without the text: an empty "final" asks again
    client.answer(RESULT_OK, 200, { "state" => "listening", "speech" => true });
    Test.assertEqual(client.pending.size(), 1);
    Test.assertEqual(client.lastChunk[0], 4);
    Test.assertEqual(client.lastChunk[1], 0);
    Test.assertEqual(client.lastChunk[3], true);
    client.answer(RESULT_OK, 200, { "state" => "heard", "heard" => "a" });
    Test.assertEqual(c.state, STATE_SENDING);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function recognizingFromHomeAssistantShowsNoLookAtFirst(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    c.onAudioData([1, 2]b);
    c.onAudioData([3, 4]b);
    client.answer(RESULT_OK, 200, { "state" => "recognizing" });
    // The logic has stopped listening; the screen keeps the listening look for now
    Test.assertEqual(c.state, STATE_RECOGNIZING);
    Test.assertEqual(c.shown.state, STATE_RECOGNIZING);
    Test.assert(!c.shown.revealed);
    // The text comes quickly: no "Recognising" was shown, so nothing is held
    client.answer(RESULT_OK, 200, { "state" => "heard", "heard" => "a" });
    Test.assertEqual(c.shown.state, STATE_SENDING);
    Test.assertEqual(c.shown.holdLeft(System.getTimer()), 0);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function recognisingWithNoAnswerIsAnErrorAfterFifteenSeconds(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    c.onAudioData([1]b);
    client.answer(RESULT_OK, 200, { "state" => "listening", "speech" => true });
    c.onSelect();
    Test.assertEqual(c.state, STATE_RECOGNIZING);
    // The answers never come back (not even an error)
    var now = System.getTimer();
    c.checkAnswers(now + 14000);
    Test.assertEqual(c.state, STATE_RECOGNIZING);
    c.checkAnswers(now + 15100);
    Test.assertEqual(c.state, STATE_ERROR);
    Test.assertEqual(c.error, Settings.text(Rez.Strings.ErrTimeout));
    Test.assertEqual(c.errorHint, Settings.text(Rez.Strings.StartToRetry));
    Test.assert(c.canRetry);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function thinkingWithNoAnswerIsAnErrorAndTheSecondSaysReopen(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    c.onAudioData([1]b);
    client.answer(RESULT_OK, 200, { "state" => "heard", "heard" => "a" });
    Test.assertEqual(c.state, STATE_SENDING);
    var now = System.getTimer();
    // "waiting" is an answer: the clock starts again
    c.checkAnswers(now + 10000);
    client.answer(RESULT_OK, 200, { "state" => "waiting" });
    now = System.getTimer();
    c.checkAnswers(now + 14000);
    Test.assertEqual(c.state, STATE_SENDING);
    // The reply poll never answers
    c.checkAnswers(now + 15100);
    Test.assertEqual(c.state, STATE_ERROR);
    Test.assertEqual(c.errorHint, Settings.text(Rez.Strings.StartToRetry));
    // Again: the second in a row says to reopen the app
    c.onSelect();
    c.onAudioData([1]b);
    client.pending = [client.pending[client.pending.size() - 1]];
    client.answer(RESULT_OK, 200, { "state" => "heard", "heard" => "b" });
    c.checkAnswers(System.getTimer() + 15100);
    Test.assertEqual(c.state, STATE_ERROR);
    Test.assertEqual(c.errorHint, Settings.text(Rez.Strings.ReopenToRetry));
    // A reply that comes: the count starts again
    c.onSelect();
    c.onAudioData([1]b);
    client.pending = [client.pending[client.pending.size() - 1]];
    client.answer(RESULT_OK, 200, { "state" => "heard", "heard" => "c" });
    client.answer(RESULT_OK, 200, { "reply" => "d", "audio" => false });
    Test.assertEqual(c.state, STATE_IDLE);
    c.onSelect();
    c.onAudioData([1]b);
    client.pending = [client.pending[client.pending.size() - 1]];
    client.answer(RESULT_OK, 200, { "state" => "heard", "heard" => "e" });
    c.checkAnswers(System.getTimer() + 15100);
    Test.assertEqual(c.errorHint, Settings.text(Rez.Strings.StartToRetry));
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function aLateReplyOfAGivenUpCommandIsIgnored(logger as Test.Logger) as Boolean {
    // BACK in "Thinking", START, a new command - the old reply poll answers late
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    c.onAudioData([1]b);
    client.answer(RESULT_OK, 200, { "state" => "heard", "heard" => "old" });
    Test.assertEqual(c.state, STATE_SENDING);
    Test.assertEqual(client.last(), "reply");
    var oldReply = client.pending[client.pending.size() - 1];
    c.onBack();
    c.onSelect();
    c.onAudioData([1]b);
    Test.assertEqual(c.state, STATE_LISTENING);
    // The new command is heard and waits for its own reply ("Thinking")
    client.pending = [client.pending[client.pending.size() - 1]];
    client.answer(RESULT_OK, 200, { "state" => "heard", "heard" => "new" });
    Test.assertEqual(c.state, STATE_SENDING);
    // Now the old command's answer comes - neither its text nor its error reaches the new command
    oldReply.invoke(new Result(RESULT_OK, 200, { "reply" => "old reply", "audio" => false }));
    Test.assertEqual(c.state, STATE_SENDING);
    Test.assertEqual(c.reply, "");
    oldReply.invoke(new Result(RESULT_SERVER, 500, null));
    Test.assertEqual(c.state, STATE_SENDING);
    Test.assertEqual(c.error, "");
    // The new command's own reply still arrives
    client.answer(RESULT_OK, 200, { "reply" => "new reply", "audio" => false });
    Test.assertEqual(c.reply, "new reply");
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function aLatePingOfTheOldKeyDoesNotUnpairTheNewOne(logger as Test.Logger) as Boolean {
    // the ping: a 401 of the ping sent with the old key must not delete the key paired since
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    Application.Properties.setValue("listenOnOpen", false);
    c.startOnce();
    Test.assertEqual(client.last(), "ping");
    var oldPing = client.pending[client.pending.size() - 1];
    // "Pair again" meanwhile, and the new key in
    c.pairAgain();
    Settings.setKey("k2");
    oldPing.invoke(new Result(RESULT_UNAUTHORIZED, 401, null));
    Test.assertEqual(Settings.key(), "k2");
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function backAfterTheCommandWasSentSaysItRunsAnyway(logger as Test.Logger) as Boolean {
    // BACK in "Thinking" stops the wait, not the command - it must not look like a cancel
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    c.onAudioData([1]b);
    client.answer(RESULT_OK, 200, { "state" => "heard", "heard" => "open the gate" });
    Test.assertEqual(c.state, STATE_SENDING);
    Test.assert(c.onBack());
    Test.assertEqual(c.state, STATE_IDLE);
    Test.assertEqual(c.popup, Settings.text(Rez.Strings.CommandSent));
    // BACK while still listening: Home Assistant is asked to cancel it (CancelTest)
    c.onBack();
    c.onSelect();
    Test.assertEqual(c.state, STATE_LISTENING);
    Test.assert(c.onBack());
    Test.assertEqual(c.popup, Settings.text(Rez.Strings.Cancelling));
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function busyHomeAssistantKeepsTheKey(logger as Test.Logger) as Boolean {
    // 503 (a reload, a restart, the pipeline failing): a message, START tries again, the key stays
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    c.onAudioData([1]b);
    client.answer(RESULT_NOT_READY, 503, null);
    Test.assertEqual(c.state, STATE_ERROR);
    Test.assertEqual(c.error, Settings.text(Rez.Strings.ErrNotReady));
    Test.assert(c.canRetry);
    Test.assert(Settings.key() != null);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function listeningEndsAtItsCapWhileSpeechGoesOn(logger as Test.Logger) as Boolean {
    // the first audio re-armed the wait timer for "nothing said" - the cap was gone; the cap is 20 s, the
    // integration's own, so its "final" comes while the integration still waits for it
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    c.onAudioData([1]b);
    client.answer(RESULT_OK, 200, { "state" => "listening", "speech" => true });
    var now = System.getTimer();
    c.checkListening(now + 19000);
    Test.assertEqual(c.state, STATE_LISTENING);
    c.checkListening(now + 20100);
    Test.assertEqual(c.state, STATE_RECOGNIZING);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function answersOnTheWayDoNotMoveTheReplyDeadline(logger as Test.Logger) as Boolean {
    // "waiting" again and again reset the no-answer clock - "Thinking" could last forever
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    c.onAudioData([1]b);
    client.answer(RESULT_OK, 200, { "state" => "heard", "heard" => "a" });
    var start = System.getTimer();
    for (var i = 0; i < 5; i++) {
        client.answer(RESULT_OK, 200, { "state" => "waiting" });
    }
    Test.assertEqual(c.state, STATE_SENDING);
    var replyPoll = client.pending[client.pending.size() - 1];
    // The last "waiting" a second ago - not the no-answer case; only the deadline can end it
    c.setAnsweredAt(start + 58000);
    c.checkAnswers(start + 59000);
    Test.assertEqual(c.state, STATE_SENDING);
    c.setAnsweredAt(start + 59500);
    c.checkAnswers(start + 60100);
    Test.assertEqual(c.state, STATE_ERROR);
    // The house still answers: a slow command, not a lost house - it may have run, so no "try again"
    // but why it is not confirmed; START takes the next command
    Test.assertEqual(c.error, Settings.text(Rez.Strings.ErrSlow));
    Test.assertEqual(c.errorHint, Settings.text(Rez.Strings.SlowHint));
    Test.assert(c.canRetry);
    // The reply comes after all (Home Assistant finished at 75 s): given up, it changes nothing
    replyPoll.invoke(new Result(RESULT_OK, 200, { "reply" => "late", "audio" => false }));
    Test.assertEqual(c.state, STATE_ERROR);
    Test.assertEqual(c.error, Settings.text(Rez.Strings.ErrSlow));
    Test.assertEqual(c.reply, "");
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function aSlowCommandIsNotALostHouse(logger as Test.Logger) as Boolean {
    // A slow command shows the connection works: the count towards "reopen the app" starts again
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    c.onAudioData([1]b);
    client.answer(RESULT_OK, 200, { "state" => "heard", "heard" => "a" });
    var start = System.getTimer();
    c.checkAnswers(start + 15100);
    Test.assertEqual(c.error, Settings.text(Rez.Strings.ErrTimeout));
    c.onSelect();
    c.onAudioData([1]b);
    client.pending = [client.pending[client.pending.size() - 1]];
    client.answer(RESULT_OK, 200, { "state" => "heard", "heard" => "b" });
    start = System.getTimer();
    c.setAnsweredAt(start + 59500);
    c.checkAnswers(start + 60100);
    Test.assertEqual(c.error, Settings.text(Rez.Strings.ErrSlow));
    // The next lost house is the first again
    c.onSelect();
    c.onAudioData([1]b);
    client.pending = [client.pending[client.pending.size() - 1]];
    client.answer(RESULT_OK, 200, { "state" => "heard", "heard" => "c" });
    c.checkAnswers(System.getTimer() + 15100);
    Test.assertEqual(c.error, Settings.text(Rez.Strings.ErrTimeout));
    Test.assertEqual(c.errorHint, Settings.text(Rez.Strings.StartToRetry));
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function anEmptyFinalIsAskedAgainAFewTimesOnly(logger as Test.Logger) as Boolean {
    // "listening" to the final sent another empty final at once, without end
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    c.onAudioData([1]b);
    client.answer(RESULT_OK, 200, { "state" => "listening" });
    c.finishListening();
    c.sendFinal();
    for (var i = 0; i < 10; i++) {
        Test.assertEqual(client.lastChunk[3], true);
        client.answer(RESULT_OK, 200, { "state" => "listening" });
        Test.assertEqual(c.state, STATE_RECOGNIZING);
        c.sendFinalAgain();
    }
    client.answer(RESULT_OK, 200, { "state" => "listening" });
    Test.assertEqual(c.state, STATE_ERROR);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function pairingSendsOneRequestAtATime(logger as Test.Logger) as Boolean {
    // every START, resume and settings change sent another pair with one on its way
    var t = ConversationTests.setUp(false);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    c.startOnce();
    c.onKeyReread();
    Test.assertEqual(client.last(), "pair");
    var calls = client.calls.size();
    c.onSelect();
    c.onSettingsChanged();
    Test.assertEqual(client.calls.size(), calls);
    // In the background and back: the old request is given up, its late answer ignored
    c.onBackground();
    c.onForeground();
    Test.assertEqual(client.calls.size(), calls + 1);
    var stale = client.pending[0];
    client.pending = client.pending.slice(1, null);
    stale.invoke(new Result(RESULT_OK, 200, { "pair_id" => "old", "code" => "111111" }));
    Test.assertEqual(c.pairing.code, "");
    client.answer(RESULT_OK, 200, { "pair_id" => "p2", "code" => "222222" });
    Test.assertEqual(c.pairing.code, "222222");
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function anEmptyKeyIsNotTakenAndTheConfirmationIsResent(logger as Test.Logger) as Boolean {
    // an empty key was stored; a lost confirming ping left Home Assistant without the watch
    var t = ConversationTests.setUp(false);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    c.startOnce();
    c.onKeyReread();
    client.answer(RESULT_OK, 200, { "pair_id" => "p1", "code" => "482913" });
    c.pairing.poll();
    client.answer(RESULT_OK, 200, { "state" => "paired", "key" => "" });
    Test.assert(Settings.key() == null);
    Test.assertEqual(client.last(), "pair");
    client.answer(RESULT_OK, 200, { "pair_id" => "p2", "code" => "123456" });
    c.pairing.poll();
    client.answer(RESULT_OK, 200, { "state" => "paired", "key" => "secret-key-from-home-assistant" });
    Test.assertEqual(client.last(), "ping");
    client.answer(RESULT_TIMEOUT, -2, null);
    Test.assertEqual(client.last(), "ping");
    client.answer(RESULT_TIMEOUT, -2, null);
    var calls = client.calls.size();
    client.answer(RESULT_TIMEOUT, -2, null);
    Test.assertEqual(client.calls.size(), calls);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function pairingStopsOnPermanentErrorsAndAfterItsCap(logger as Test.Logger) as Boolean {
    // an https error kept polling every few seconds; nothing ended the pairing screen
    var t = ConversationTests.setUp(false);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    c.startOnce();
    c.onKeyReread();
    client.answer(RESULT_HTTPS, -1001, null);
    Test.assertEqual(c.pairing.notice, Settings.text(Rez.Strings.ErrHttps));
    // START asks again; then, past the cap, the pairing stops with a note
    c.onSelect();
    Test.assertEqual(client.last(), "pair");
    client.answer(RESULT_OK, 200, { "pair_id" => "p1", "code" => "482913" });
    c.pairing.setSince(System.getTimer() - 600100);
    var calls = client.calls.size();
    c.pairing.poll();
    Test.assertEqual(client.calls.size(), calls);
    Test.assertEqual(c.pairing.notice, Settings.text(Rez.Strings.PairGaveUp));
    Test.assertEqual(c.pairing.code, "");
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function aNewAddressWhileACodeShowsStartsANewPairing(logger as Test.Logger) as Boolean {
    // after an address change the old pairing (for the old house) was polled
    var t = ConversationTests.setUp(false);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    c.startOnce();
    c.onKeyReread();
    client.answer(RESULT_OK, 200, { "pair_id" => "p1", "code" => "482913" });
    Test.assert(Settings.pairingInProgress() != null);
    Application.Properties.setValue("houseUrl", "https://other.example.org");
    c.onSettingsChanged();
    Test.assertEqual(client.last(), "pair");
    Test.assertEqual(c.pairing.code, "");
    Test.assert(Settings.pairingInProgress() == null);
    ConversationTests.tearDown(c);
    return true;
}

//! What HaClient.startCommand sends, without the phone
(:test)
class ChunkSpy extends HaClient {

    var sent as Array = [];

    function initialize() {
        HaClient.initialize("test");
    }

    function sendChunk(session as String, offset as Number, audio as ByteArray, textOnly as Boolean,
            final as Boolean, done as Method(result as Result) as Void, wanted as (Method() as Boolean) or Null) as Void {
        sent = [session, offset, audio.size(), textOnly, final];
    }
}

(:test)
function theStartIsAnEmptyChunkAtOffsetZero(logger as Test.Logger) as Boolean {
    var spy = new ChunkSpy();
    spy.startCommand("s1", true, new ResultBox().method(:done), null);
    Test.assertEqual(spy.sent.toString(), ["s1", 0, 0, true, false].toString());
    return true;
}

(:test)
function startTellsHomeAssistantBeforeTheFirstAudio(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    Test.assertEqual(c.state, STATE_LISTENING);
    Test.assertEqual(client.starts.size(), 1);
    Test.assertEqual(client.starts[0][1], false);
    Test.assertEqual(client.calls.indexOf("chunk"), -1);
    // The first audio goes at once at offset 0, not waiting for the start's answer
    c.onAudioData([1, 2]b);
    Test.assertEqual(client.last(), "chunk");
    Test.assertEqual(client.lastChunk.toString(), [0, 2, false, false].toString());
    // The next command starts with its own session
    client.answer(RESULT_OK, 200, { "state" => "heard", "heard" => "x" });
    client.answer(RESULT_OK, 200, { "reply" => "y", "audio" => false });
    c.onSelect();
    Test.assertEqual(client.starts.size(), 2);
    Test.assert(!(client.starts[1][0] as String).equals(client.starts[0][0] as String));
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function theStartCarriesTextOnly(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(true);
    Settings.setTextOnly(true);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    Test.assertEqual(client.starts[0][1], true);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function aFailedStartChangesNothing(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    var calls = client.calls.size();
    client.startAnswers[0].invoke(new Result(RESULT_TIMEOUT, -2, null));
    client.startAnswers[0].invoke(new Result(RESULT_SERVER, 503, { "error" => "not_ready" }));
    Test.assertEqual(c.state, STATE_LISTENING);
    Test.assertEqual(c.error, "");
    Test.assertEqual(client.calls.size(), calls);  // nothing sent again
    Test.assertEqual(client.starts.size(), 1);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function noStartWhenTheMicrophoneFails(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    var recorder = t[2] as FakeRecorder;
    recorder.fails = true;
    ConversationTests.open(c, client);
    Test.assertEqual(c.state, STATE_ERROR);
    Test.assertEqual(client.starts.size(), 0);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function anEmptyReplyIsDoneAndAnUnknownAnswerAnError(logger as Test.Logger) as Boolean {
    // The agent said nothing: the command went through - "Done" under it, now and in the history
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    c.onAudioData([1]b);
    client.answerLast(RESULT_OK, 200, { "state" => "heard", "heard" => "Zgaś światło" });
    // The integration marks it with a voice, but there is no voice of nothing: none is asked for
    var calls = client.calls.size();
    client.answerLast(RESULT_OK, 200, { "reply" => "", "audio" => true });
    Test.assertEqual(c.state, STATE_IDLE);
    Test.assertEqual(client.calls.size(), calls);
    Test.assert(c.answeredEmpty);
    c.onSelect();
    Test.assert(c.history[c.history.size() - 1].empty);
    Test.assert(!c.answeredEmpty);
    ConversationTests.tearDown(c);
    // An answer that says neither "waiting", "nothing" nor a reply: not taken for one - with the protocol
    // in agreement, the versions drifted apart: "update the integration", START does not try again
    t = ConversationTests.setUp(true);
    c = t[0] as Conversation;
    client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    c.onAudioData([1]b);
    client.answerLast(RESULT_OK, 200, { "state" => "heard", "heard" => "Zgaś światło" });
    client.answerLast(RESULT_OK, 200, { "state" => "thinking" });
    Test.assertEqual(c.state, STATE_ERROR);
    Test.assert(!c.canRetry);
    Test.assertEqual(c.error, Settings.text(Rez.Strings.ErrUpdateIntegration));
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function aTapRightAfterStartDoesNotEndTheCommand(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(true);
    Application.Properties.setValue("listenOnOpen", false);
    var c = t[0] as Conversation;
    var delegate = new AssistDelegate(c, new Scroller());
    c.startOnce();
    delegate.onKeyPressed(new WatchUi.KeyEvent(WatchUi.KEY_ENTER, WatchUi.PRESS_TYPE_DOWN));
    delegate.onSelect();
    Test.assertEqual(c.state, STATE_LISTENING);
    // A tap (or a palm) right after: START's press is used up - listening goes on, no "final"
    delegate.onSelect();
    Test.assertEqual(c.state, STATE_LISTENING);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function pairingAgainLeavesNoDoneOnTheEmptyScreen(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    c.onAudioData([1]b);
    client.answerLast(RESULT_OK, 200, { "state" => "heard", "heard" => "Zgaś światło" });
    client.answerLast(RESULT_OK, 200, { "reply" => "", "audio" => false });
    Test.assert(c.answeredEmpty);
    c.onPaired();
    Test.assert(!c.answeredEmpty);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function anAppOpenedAndLeftBeforeItsCheckDoesNotListen(logger as Test.Logger) as Boolean {
    // "Listen as soon as it opens": the user goes to the watch face before Home Assistant has answered
    // the check - the microphone does not open there; START on return
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    var recorder = t[2] as FakeRecorder;
    c.startOnce();
    c.onBackground();
    client.answer(RESULT_OK, 200, {});
    c.onConnected();
    Test.assert(!recorder.started);
    Test.assert(c.state != STATE_LISTENING);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function backFromTheBackgroundStartWorksAndTheIdleTimeRan(logger as Test.Logger) as Boolean {
    // Opened, left before the check answered: idle with its idle time running; back on screen START listens
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    c.startOnce();
    c.onBackground();
    client.answer(RESULT_OK, 200, {});
    c.onConnected();
    Test.assertEqual(c.state, STATE_IDLE);
    Test.assert(c.idle.armed);
    c.onForeground();
    c.onSelect();
    Test.assertEqual(c.state, STATE_LISTENING);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function closingGivesUpThePairingsConfirmingPing(logger as Test.Logger) as Boolean {
    // Paired, the confirming ping on its way, the app closes: a late failure sends no ping again
    var t = ConversationTests.setUp(false);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    c.startOnce();
    c.onKeyReread();
    client.answer(RESULT_OK, 200, { "pair_id" => "p1", "code" => "482913" });
    c.pairing.poll();
    client.answer(RESULT_OK, 200, { "state" => "paired", "key" => "secret-key-from-home-assistant" });
    Test.assertEqual(client.last(), "ping");
    c.shutdown();
    var calls = client.calls.size();
    client.answerLast(RESULT_ERROR, -101, null);
    Test.assertEqual(client.calls.size(), calls);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function theEmptyStartIsGivenUpWithItsCommand(logger as Test.Logger) as Boolean {
    // BACK cancels the command: its empty start is no longer wanted - a timeout does not send it again
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    var wanted = client.startWanted[client.startWanted.size() - 1] as Method() as Boolean;
    Test.assert(wanted.invoke());
    c.onAudioData([1]b);
    c.onBack();
    Test.assert(!wanted.invoke());
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function theMenuOpenWhenTheAppGoesAwayLeavesTheIdleTimeRunning(logger as Test.Logger) as Boolean {
    // Our menu stops the idle time (it would close the app under the menu in use); taken away with the menu
    // open, the app closes in the background as always - back on screen under the menu, it stops again
    var t = ConversationTests.setUp(true);
    Application.Properties.setValue("listenOnOpen", false);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    Test.assert(c.idle.armed);
    c.onCovered();
    Test.assert(!c.idle.armed);
    c.onBackground();
    Test.assert(c.idle.armed);
    c.onForeground();
    Test.assert(!c.idle.armed);
    c.onUncovered();
    Test.assert(c.idle.armed);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function aSettingsChangeInTheBackgroundPairsOnlyOnReturn(logger as Test.Logger) as Boolean {
    // The key cleared in the Connect IQ app while the app is away: pairing waits for the screen - nothing asks
    // the house unseen
    var t = ConversationTests.setUp(true);
    Application.Properties.setValue("listenOnOpen", false);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    c.onBackground();
    Settings.clearKey();
    var calls = client.calls.size();
    c.onSettingsChanged();
    Test.assertEqual(c.state, STATE_PAIRING);
    Test.assertEqual(client.calls.size(), calls);
    c.onForeground();
    Test.assertEqual(client.last(), "pair");
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function theMenuAndTheBackgroundDuringACommandArmNoIdleTime(logger as Test.Logger) as Boolean {
    // "Thinking", the menu, then the watch face: the command is not idle - no idle time may close the app
    // while the reply is coming or its voice plays
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    c.onAudioData([1]b);
    client.answerLast(RESULT_OK, 200, { "state" => "heard", "heard" => "a" });
    Test.assertEqual(c.state, STATE_SENDING);
    c.onCovered();
    c.onBackground();
    Test.assert(!c.idle.armed);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function aKeyClearedInTheBackgroundLeavesTheIdleTimeThere(logger as Test.Logger) as Boolean {
    // Pairing waits for the screen; meanwhile the app closes in the background as always. Back on screen,
    // pairing has no idle time and asks the house
    var t = ConversationTests.setUp(true);
    Application.Properties.setValue("listenOnOpen", false);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    c.onBackground();
    Settings.clearKey();
    c.onSettingsChanged();
    Test.assert(c.idle.armed);
    c.onForeground();
    Test.assert(!c.idle.armed);
    Test.assertEqual(client.last(), "pair");
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function theEmptyStartIsGivenUpOnClosingAndOnTheNextCommand(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    var first = client.startWanted[client.startWanted.size() - 1] as Method() as Boolean;
    c.onAudioData([1]b);
    client.answerLast(RESULT_OK, 200, { "state" => "nothing" });
    c.onSelect();  // the next command
    Test.assert(!first.invoke());
    var second = client.startWanted[client.startWanted.size() - 1] as Method() as Boolean;
    Test.assert(second.invoke());
    c.shutdown();
    Test.assert(!second.invoke());
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function aReplyArrivingAwayUnderTheMenuLeavesTheIdleTimeRunning(logger as Test.Logger) as Boolean {
    // "Thinking", our menu, the watch face; the reply comes meanwhile: the app is idle and away - it closes in
    // the background as always; back on screen under the menu the countdown stops, and runs again when it closes
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    c.onAudioData([1]b);
    client.answerLast(RESULT_OK, 200, { "state" => "heard", "heard" => "a" });
    c.onCovered();
    c.onBackground();
    Test.assert(!c.idle.armed);
    client.answerLast(RESULT_OK, 200, { "reply" => "b", "audio" => false });
    Test.assertEqual(c.state, STATE_IDLE);
    Test.assert(c.idle.armed);
    c.onForeground();
    Test.assert(!c.idle.armed);
    c.onUncovered();
    Test.assert(c.idle.armed);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function textOnlyFromTheMenuStartsNoIdleTimeUnderIt(logger as Test.Logger) as Boolean {
    // The menu stays open after the switch: its countdown would put "Exit?" over it and close the app
    var t = ConversationTests.setUp(true);
    Application.Properties.setValue("listenOnOpen", false);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    c.onCovered();
    Test.assert(!c.idle.armed);
    c.setTextOnly(true);
    Test.assert(!c.idle.armed);
    c.onUncovered();
    Test.assert(c.idle.armed);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function aTooLateCommandUnderTheMenuGetsNoIdleTime(logger as Test.Logger) as Boolean {
    // BACK while listening, the menu, "too late" - the command goes on (Thinking, the reply): closing the
    // menu must not start the idle time during it
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    c.onAudioData([1]b);
    c.onBack();
    c.onCovered();
    client.answerLast(RESULT_OK, 200, { "state" => "too_late", "heard" => "Open the gate" });
    c.afterTooLate();  // the wait after "too late", called here
    Test.assertEqual(c.state, STATE_SENDING);
    c.onUncovered();
    Test.assert(!c.idle.armed);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function theExitQuestionAskedAwayUnderTheMenuKeepsCounting(logger as Test.Logger) as Boolean {
    // Our menu, the watch face; the idle warning fires in the background and puts "Exit?" up. Back on screen the
    // question says the app closes in 10 s - its countdown goes on. "No": the countdown stops, and the idle time
    // starts again when the menu closes
    var t = ConversationTests.setUp(true);
    Application.Properties.setValue("listenOnOpen", false);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    c.onCovered();
    c.onBackground();
    Test.assert(c.idle.armed);
    c.idle.onWarning();
    Test.assert(c.askingExit());
    c.onForeground();
    Test.assert(c.idle.armed);
    Test.assert(c.idle.countdown > 0);
    c.answerExit(false);
    Test.assert(!c.askingExit());
    Test.assert(!c.idle.armed);
    Test.assertEqual(c.idle.countdown, 0);
    c.onUncovered();
    Test.assert(c.idle.armed);
    ConversationTests.tearDown(c);
    return true;
}

//! A pairing showing its code (asking the house) - the start of the idle-time tests below
function pairingWithACode(c as Conversation, client as FakeClient) as Void {
    c.startOnce();
    c.onKeyReread();
    client.answer(RESULT_OK, 200, { "pair_id" => "p1", "code" => "482913" });
}

(:test)
function aPairingTakenAwayClosesInTheBackgroundAndGoesOnOnReturn(logger as Test.Logger) as Boolean {
    // No idle time only while pairing goes on on screen: taken to the watch face it pauses and the app closes in
    // the background as always; back on screen the pairing goes on, with no idle time
    var t = ConversationTests.setUp(false);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    pairingWithACode(c, client);
    Test.assert(!c.idle.armed);
    c.onBackground();
    Test.assert(c.idle.armed);
    c.onForeground();
    Test.assert(!c.idle.armed);
    Test.assert(c.pairing.isActive());
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function aPairingThatGaveUpKeepsItsIdleTime(logger as Test.Logger) as Boolean {
    // A pairing that gave up keeps its idle time through our menu and "No" to "Exit?" - the app closes by itself
    var t = ConversationTests.setUp(false);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    pairingWithACode(c, client);
    c.pairing.setSince(System.getTimer() - 600100);
    c.pairing.poll();
    Test.assertEqual(c.pairing.noticeKind, PAIR_NOTICE_GAVE_UP);
    Test.assert(c.idle.armed);
    c.onCovered();
    c.onUncovered();
    Test.assert(c.idle.armed);
    c.idle.onWarning();
    c.answerExit(false);
    Test.assert(c.idle.armed);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function aPairingStoppedByAnErrorHasItsIdleTime(logger as Test.Logger) as Boolean {
    // An error that asking again does not help (https) stops the pairing; the app has its idle time
    var t = ConversationTests.setUp(false);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    c.startOnce();
    c.onKeyReread();
    client.answer(RESULT_HTTPS, -1001, null);
    Test.assertEqual(c.pairing.noticeKind, PAIR_NOTICE_ERROR);
    Test.assert(!c.pairing.isActive());
    Test.assert(c.idle.armed);
    // START asks again: pairing goes on on screen, with no idle time, and says what to do - not the old error
    c.onSelect();
    Test.assertEqual(client.last(), "pair");
    Test.assert(!c.idle.armed);
    Test.assertEqual(c.pairing.noticeKind, PAIR_NOTICE_OPEN_IN_HA);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function aPairingThatGaveUpWaitsForStartAfterTheBackground(logger as Test.Logger) as Boolean {
    // Back from the background a pairing that gave up waits for START under its note; START asks at once
    var t = ConversationTests.setUp(false);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    pairingWithACode(c, client);
    c.pairing.setSince(System.getTimer() - 600100);
    c.pairing.poll();
    c.onBackground();
    var calls = client.calls.size();
    c.onForeground();
    Test.assertEqual(client.calls.size(), calls);
    Test.assertEqual(c.pairing.noticeKind, PAIR_NOTICE_GAVE_UP);
    // START: the kept pairing is asked again at once (polled - Home Assistant says if it is over), and the note
    // "gave up" goes
    c.onSelect();
    Test.assertEqual(client.calls.size(), calls + 1);
    Test.assert(c.pairing.noticeKind != PAIR_NOTICE_GAVE_UP);
    Test.assert(c.pairing.isActive());
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function aPairingStoppedByAPollErrorShowsItAndStartAsksAgain(logger as Test.Logger) as Boolean {
    // An error asking again does not help, while a code shows: the code goes (it is no longer polled) and the
    // error shows; the app has its idle time; a change in the Connect IQ app starts the pairing again
    var t = ConversationTests.setUp(false);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    pairingWithACode(c, client);
    c.pairing.poll();
    client.answer(RESULT_HTTPS, -1001, null);
    Test.assertEqual(c.pairing.noticeKind, PAIR_NOTICE_ERROR);
    Test.assertEqual(c.pairing.code, "");
    Test.assert(!c.pairing.isActive());
    Test.assert(c.idle.armed);
    var calls = client.calls.size();
    c.onSettingsChanged();
    Test.assert(c.pairing.isActive());
    Test.assertEqual(client.calls.size(), calls + 1);
    Test.assert(!c.idle.armed);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function aSettingsChangeUnderTheExitQuestionKeepsItsCountdown(logger as Test.Logger) as Boolean {
    // A pairing that gave up, "Exit?" up; a change in the Connect IQ app starts the pairing again behind the
    // question - the question's countdown goes on
    var t = ConversationTests.setUp(false);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    pairingWithACode(c, client);
    c.pairing.setSince(System.getTimer() - 600100);
    c.pairing.poll();
    Settings.clearPairingInProgress();
    Test.assert(c.idle.armed);
    c.idle.onWarning();
    c.onSettingsChanged();
    Test.assert(c.idle.armed);
    Test.assert(c.idle.countdown > 0);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function theExitQuestionAskedAwayDuringPairingKeepsCounting(logger as Test.Logger) as Boolean {
    // Pairing, the watch face; the idle warning fires away and puts "Exit?" up. Back on screen the pairing goes on
    // behind the question, and the question's countdown goes on; "No": pairing on screen, no idle time
    var t = ConversationTests.setUp(false);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    pairingWithACode(c, client);
    c.onBackground();
    c.idle.onWarning();
    Test.assert(c.askingExit());
    c.onForeground();
    Test.assert(c.pairing.isActive());
    Test.assert(c.idle.armed);
    Test.assert(c.idle.countdown > 0);
    c.answerExit(false);
    Test.assert(!c.idle.armed);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function aSecondIdleWarningDoesNotAskTwice(logger as Test.Logger) as Boolean {
    // "Exit?" already up: a second warning puts no second question over it
    var t = ConversationTests.setUp(true);
    Application.Properties.setValue("listenOnOpen", false);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    var asker = new ExitAsker();
    c.onAskExit = asker.method(:ask);
    ConversationTests.open(c, client);
    c.idle.onWarning();
    c.onIdleWarning();
    Test.assertEqual(asker.asked, 1);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function noAddressHasTheIdleTime(logger as Test.Logger) as Boolean {
    // Pairing with no house address asks nothing and waits for the Connect IQ app: the app has its idle time; the
    // address set there starts the pairing, with no idle time
    var t = ConversationTests.setUp(false);
    Application.Properties.setValue("houseUrl", "");
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    c.startOnce();
    c.onKeyReread();
    Test.assertEqual(c.pairing.noticeKind, PAIR_NOTICE_NO_ADDRESS);
    Test.assert(c.idle.armed);
    Application.Properties.setValue("houseUrl", "https://house.example");
    c.onSettingsChanged();
    Test.assertEqual(client.last(), "pair");
    Test.assert(!c.idle.armed);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function aNewAddressUnderTheExitQuestionKeepsItsCountdown(logger as Test.Logger) as Boolean {
    // "Exit?" up on an idle app; the address changes in the Connect IQ app - pairing starts behind the question,
    // whose countdown goes on
    var t = ConversationTests.setUp(true);
    Application.Properties.setValue("listenOnOpen", false);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    c.idle.onWarning();
    Test.assert(c.askingExit());
    Settings.clearKey();
    c.onSettingsChanged();
    Test.assertEqual(c.state, STATE_PAIRING);
    Test.assert(c.idle.armed);
    Test.assert(c.idle.countdown > 0);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function anAddressSetWhileAwayStartsTheStoppedPairingOnReturn(logger as Test.Logger) as Boolean {
    // No address, the watch face; the address set in the Connect IQ app meanwhile is not lost: back on screen
    // the pairing asks the house, with no idle time
    var t = ConversationTests.setUp(false);
    Application.Properties.setValue("houseUrl", "");
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    c.startOnce();
    c.onKeyReread();
    c.onBackground();
    Application.Properties.setValue("houseUrl", "https://house.example");
    c.onSettingsChanged();
    Test.assertEqual(client.calls.size(), 0);
    c.onForeground();
    Test.assertEqual(client.last(), "pair");
    Test.assert(c.pairing.isActive());
    Test.assert(!c.idle.armed);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function theExitQuestionsCountdownIsNotStartedAgainUnderIt(logger as Test.Logger) as Boolean {
    // "Exit?" up (put up away during pairing); the pairing stops on an error behind it: its idle time does not
    // start the countdown over - the question said 10 s
    var t = ConversationTests.setUp(false);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    pairingWithACode(c, client);
    c.onBackground();
    c.idle.onWarning();
    c.onForeground();
    client.answer(RESULT_HTTPS, -1001, null);
    Test.assertEqual(c.pairing.noticeKind, PAIR_NOTICE_ERROR);
    Test.assert(c.askingExit());
    Test.assert(c.idle.countdown > 0);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function aSettingsSaveWithNoAddressKeepsTheIdleTime(logger as Test.Logger) as Boolean {
    // No address; the Connect IQ app's settings saved, still with none: the pairing stays stopped and the app
    // keeps its idle time
    var t = ConversationTests.setUp(false);
    Application.Properties.setValue("houseUrl", "");
    var c = t[0] as Conversation;
    c.startOnce();
    c.onKeyReread();
    Test.assert(c.idle.armed);
    c.onSettingsChanged();
    Test.assertEqual(c.pairing.noticeKind, PAIR_NOTICE_NO_ADDRESS);
    Test.assert(c.idle.armed);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function anAddressClearedWhileAwayKeepsTheIdleTime(logger as Test.Logger) as Boolean {
    // A pairing that gave up, the watch face; the address cleared in the Connect IQ app meanwhile. Back on screen
    // the pairing has no address to ask - it says so, and the app keeps its idle time
    var t = ConversationTests.setUp(false);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    pairingWithACode(c, client);
    c.pairing.setSince(System.getTimer() - 600100);
    c.pairing.poll();
    c.onBackground();
    Application.Properties.setValue("houseUrl", "");
    c.onSettingsChanged();
    c.onForeground();
    Test.assertEqual(c.pairing.noticeKind, PAIR_NOTICE_NO_ADDRESS);
    Test.assert(c.idle.armed);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function pairingBegunAwayUnderTheExitQuestionKeepsItsCountdown(logger as Test.Logger) as Boolean {
    // An idle app away, "Exit?" up there; the key goes meanwhile (a new address, or a 401): the pairing waits for
    // the screen and the question's countdown is not started over
    var t = ConversationTests.setUp(true);
    Application.Properties.setValue("listenOnOpen", false);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    c.onBackground();
    c.idle.onWarning();
    Settings.clearKey();
    c.onSettingsChanged();
    Test.assertEqual(c.state, STATE_PAIRING);
    Test.assert(c.askingExit());
    Test.assert(c.idle.countdown > 0);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function anAddressReadOnReturnUnderTheExitQuestionKeepsItsCountdown(logger as Test.Logger) as Boolean {
    // No address, the watch face, "Exit?" up there; the address set meanwhile. Back on screen the pairing starts
    // behind the question, whose countdown goes on
    var t = ConversationTests.setUp(false);
    Application.Properties.setValue("houseUrl", "");
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    c.startOnce();
    c.onKeyReread();
    c.onBackground();
    c.idle.onWarning();
    Application.Properties.setValue("houseUrl", "https://house.example");
    c.onForeground();
    Test.assertEqual(client.last(), "pair");
    Test.assert(c.askingExit());
    Test.assert(c.idle.armed);
    Test.assert(c.idle.countdown > 0);
    ConversationTests.tearDown(c);
    return true;
}

//! Counts the calls of a callback
class CallCounter {

    var calls as Number = 0;

    function initialize() {
    }

    function call() as Void {
        calls++;
    }
}

(:test)
function aMenuLeftAloneLetsTheIdleTimeRunUnderIt(logger as Test.Logger) as Boolean {
    // Our menu with no action for its limit is no longer in use: the app's idle time runs under it ("Exit?" over the
    // menu) - a menu left open (on screen, or away with the system not telling) does not keep the app open
    var t = ConversationTests.setUp(true);
    Application.Properties.setValue("listenOnOpen", false);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    c.onCovered();
    Test.assert(c.idle.menu);
    Test.assert(!c.idle.armed);
    c.idle.onMenuIdle();
    Test.assert(!c.idle.menu);
    Test.assert(c.idle.armed);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function usingTheMenuStopsItsIdleTimeAndStartsItsLimitAgain(logger as Test.Logger) as Boolean {
    // The limit ran out, then the menu is used: it is in use again - the idle time stands still, the limit restarts
    var t = ConversationTests.setUp(true);
    Application.Properties.setValue("listenOnOpen", false);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    c.onCovered();
    c.idle.onMenuIdle();
    Test.assert(c.idle.armed);
    c.onMenuUsed();
    Test.assert(!c.idle.armed);
    Test.assert(c.idle.menu);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function theExitQuestionOverTheMenuAndNo(logger as Test.Logger) as Boolean {
    // The idle time under the menu puts "Exit?" over it; "No": the menu is there, with its limit again
    var t = ConversationTests.setUp(true);
    Application.Properties.setValue("listenOnOpen", false);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    var asker = new ExitAsker();
    c.onAskExit = asker.method(:ask);
    ConversationTests.open(c, client);
    c.onCovered();
    c.idle.onMenuIdle();
    c.idle.onWarning();
    Test.assertEqual(asker.asked, 1);
    // An action in the menu cannot come under the question; if it did, the countdown goes on
    c.onMenuUsed();
    Test.assert(c.idle.countdown > 0);
    c.answerExit(false);
    Test.assert(!c.idle.armed);
    Test.assert(c.idle.menu);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function theMenusLimitEndsWhenTheMenuCloses(logger as Test.Logger) as Boolean {
    // The menu closed during a command (no idle time to start): its limit ends with it
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    c.onAudioData([1]b);
    client.answerLast(RESULT_OK, 200, { "state" => "heard", "heard" => "a" });
    c.onCovered();
    Test.assert(c.idle.menu);
    c.onUncovered();
    Test.assert(!c.idle.menu);
    Test.assert(!c.idle.armed);
    ConversationTests.tearDown(c);
    return true;
}

//! Stands for a view that cannot show "Exit?" (the watch refusing a view while away)
class RefusingAsker {

    function initialize() {
    }

    function ask() as Void {
        throw new Lang.Exception();
    }
}

(:test)
function theCountdownRunsWhenTheQuestionCannotShow(logger as Test.Logger) as Boolean {
    // The countdown starts before "Exit?" is put up: a question that cannot show does not keep the app open
    var t = ConversationTests.setUp(true);
    Application.Properties.setValue("listenOnOpen", false);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    var idle = new FakeIdleClose(c.method(:onIdleWarning));
    c.idle = idle;
    c.onAskExit = new RefusingAsker().method(:ask);
    ConversationTests.open(c, client);
    idle.onWarning();
    Test.assertEqual(idle.countdown, IDLE_COUNTDOWN_MS / 1000);
    for (var i = 0; i < IDLE_COUNTDOWN_MS / 1000; i++) {
        idle.onCountdown();
    }
    Test.assert(idle.exited);
    ConversationTests.tearDown(c);
    return true;
}

//! A command sent and heard, the reply on its way - the start of the menu tests during a command below
function commandOnItsWay(c as Conversation, client as FakeClient) as Void {
    ConversationTests.open(c, client);
    c.onAudioData([1]b);
    client.answerLast(RESULT_OK, 200, { "state" => "heard", "heard" => "a" });
}

(:test)
function goingAwayEndsTheMenusLimit(logger as Test.Logger) as Boolean {
    // A command, our menu, the watch face (the system telling): away the idle time covers the menu as before - the
    // menu's limit ends; a command has no idle time either
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    commandOnItsWay(c, client);
    c.onCovered();
    Test.assert(c.idle.menu);
    c.onBackground();
    Test.assert(!c.idle.menu);
    Test.assert(!c.idle.armed);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function usingTheMenuAwayLeavesTheIdleTime(logger as Test.Logger) as Boolean {
    // Away, the idle time runs under our menu: an action in the menu does not put the menu's limit in its place
    var t = ConversationTests.setUp(true);
    Application.Properties.setValue("listenOnOpen", false);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    c.onCovered();
    c.onBackground();
    Test.assert(c.idle.armed);
    c.onMenuUsed();
    Test.assert(c.idle.armed);
    Test.assert(!c.idle.menu);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function backUnderTheMenuItsLimitRuns(logger as Test.Logger) as Boolean {
    // Away under our menu, then back on screen under it: the idle time stops, and the menu has its limit again
    var t = ConversationTests.setUp(true);
    Application.Properties.setValue("listenOnOpen", false);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    c.onCovered();
    c.onBackground();
    c.onForeground();
    Test.assert(!c.idle.armed);
    Test.assert(c.idle.menu);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function noToTheExitQuestionUnderTheMenuStartsItsLimit(logger as Test.Logger) as Boolean {
    // "Exit?" put up away under our menu, back on screen, "No": the menu is there again - with its limit
    var t = ConversationTests.setUp(true);
    Application.Properties.setValue("listenOnOpen", false);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    c.onCovered();
    c.onBackground();
    c.idle.onWarning();
    c.onForeground();
    c.answerExit(false);
    Test.assert(!c.idle.armed);
    Test.assert(c.idle.menu);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function noToTheExitQuestionUnderTheMenuDuringPairingStartsItsLimit(logger as Test.Logger) as Boolean {
    // Pairing, our menu, away, "Exit?" there, back and "No": the pairing goes on with no idle time - and the menu has
    // its limit (nothing else would end it)
    var t = ConversationTests.setUp(false);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    pairingWithACode(c, client);
    c.onCovered();
    c.onBackground();
    c.idle.onWarning();
    c.onForeground();
    c.answerExit(false);
    Test.assert(c.pairing.isActive());
    Test.assert(!c.idle.armed);
    Test.assert(c.idle.menu);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function aMenuOpenedAwayGetsNoLimit(logger as Test.Logger) as Boolean {
    // Marked away (the system told it): the idle time covers the menu there, not the menu's limit
    var t = ConversationTests.setUp(true);
    Application.Properties.setValue("listenOnOpen", false);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    c.onBackground();
    c.onCovered();
    Test.assert(!c.idle.menu);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function pairingUnderTheMenuKeepsItsLimit(logger as Test.Logger) as Boolean {
    // Pairing, our menu, away and back under it: the pairing goes on with no idle time, and the menu keeps a limit
    var t = ConversationTests.setUp(false);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    pairingWithACode(c, client);
    c.onCovered();
    c.onBackground();
    c.onForeground();
    Test.assert(c.pairing.isActive());
    Test.assert(!c.idle.armed);
    Test.assert(c.idle.menu);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function theMenusLimitDuringACommandArmsNoIdleTime(logger as Test.Logger) as Boolean {
    // The menu's limit runs out during a command: no idle time under it - a command has none
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    commandOnItsWay(c, client);
    c.onCovered();
    c.idle.onMenuIdle();
    Test.assert(!c.idle.armed);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function aLateMenuLimitArmsNothing(logger as Test.Logger) as Boolean {
    // The menu closed by BACK just before its limit ran out: the late fire arms nothing
    var t = ConversationTests.setUp(true);
    Application.Properties.setValue("listenOnOpen", false);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    c.onCovered();
    c.onUncovered();
    c.idle.stop();
    c.onMenuIdle();
    Test.assert(!c.idle.armed);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function aStoppedMenuLimitFiresNothing(logger as Test.Logger) as Boolean {
    // The timer's own guard: a menu limit stopped or replaced meanwhile does nothing when a late fire comes
    var counter = new CallCounter();
    var idle = new IdleClose(counter.method(:call));
    idle.armMenu(MENU_IDLE_MS, counter.method(:call));
    idle.stop();
    idle.onMenuIdle();
    Test.assertEqual(counter.calls, 0);
    return true;
}

(:test)
function keepListeningUnderTheMenuAfterATripAwayKeepsItsLimit(logger as Test.Logger) as Boolean {
    // "Keep listening", a command, our menu, away and back, then the reply: no microphone under the menu - and the
    // menu has its limit (away ended it)
    var t = ConversationTests.setUp(true);
    Application.Properties.setValue("afterReply", 1);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    commandOnItsWay(c, client);
    c.onCovered();
    c.onBackground();
    c.onForeground();
    Test.assert(c.idle.menu);
    client.answerLast(RESULT_OK, 200, { "reply" => "b", "audio" => false });
    Test.assertEqual(c.state, STATE_IDLE);
    Test.assert(c.idle.menu);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function keepListeningUnderAMenuWithNoLimitStartsIt(logger as Test.Logger) as Boolean {
    // A command, the menu's limit ran out (no idle time during a command), then the reply with "keep listening":
    // under the menu - its limit again, or nothing would close the app
    var t = ConversationTests.setUp(true);
    Application.Properties.setValue("afterReply", 1);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    commandOnItsWay(c, client);
    c.onCovered();
    c.idle.onMenuIdle();
    Test.assert(!c.idle.menu);
    client.answerLast(RESULT_OK, 200, { "reply" => "b", "audio" => false });
    Test.assert(c.idle.menu);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function aReplyUnderTheMenuDoesNotRestartItsIdleTime(logger as Test.Logger) as Boolean {
    // The menu's limit ran out on an idle app (the idle time under the menu); a late answer that arms the idle time
    // does not put the menu's limit back in its place
    var t = ConversationTests.setUp(true);
    Application.Properties.setValue("listenOnOpen", false);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    c.onCovered();
    c.idle.onMenuIdle();
    Test.assert(c.idle.armed);
    c.onPairingGaveUp();  // one of the paths through armIdleExit
    Test.assert(c.idle.armed);
    Test.assert(!c.idle.menu);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function theExitQuestionOverAStoppedPairingKeepsCountingAway(logger as Test.Logger) as Boolean {
    // A pairing that gave up, "Exit?" up, then the watch face: the question's 10 s go on - going away does not start
    // the idle time over
    var t = ConversationTests.setUp(false);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    pairingWithACode(c, client);
    c.pairing.setSince(System.getTimer() - 600100);
    c.pairing.poll();
    c.idle.onWarning();
    Test.assert(c.askingExit());
    c.onBackground();
    Test.assert(c.idle.countdown > 0);
    ConversationTests.tearDown(c);
    return true;
}

//! Stands for the view's check that its "Exit?" is still on top
class QuestionOnTop {

    var gone as Boolean = false;

    function initialize() {
    }

    function isGone() as Boolean {
        return gone;
    }
}

(:test)
function theExitQuestionGoneWithNoAnswerIsNo(logger as Test.Logger) as Boolean {
    // BACK on "Exit?" closes the watch's question and tells the app nothing: the countdown notices it gone, takes it
    // as "No" - the app stays (and asks again later), it does not close 10 s after
    var t = ConversationTests.setUp(true);
    Application.Properties.setValue("listenOnOpen", false);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    var idle = new FakeIdleClose(c.method(:onIdleWarning));
    idle.onTick = c.method(:onCountdownTick);
    c.idle = idle;
    var onTop = new QuestionOnTop();
    c.exitQuestionGone = onTop.method(:isGone);
    ConversationTests.open(c, client);
    idle.onWarning();
    idle.onCountdown();
    Test.assert(c.askingExit());
    onTop.gone = true;
    for (var i = 0; i < IDLE_COUNTDOWN_MS / 1000; i++) {
        idle.onCountdown();
    }
    Test.assert(!idle.exited);
    Test.assert(!c.askingExit());
    Test.assert(idle.armed);
    Test.assertEqual(idle.countdown, 0);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function theExitQuestionStillUpCountsToTheEnd(logger as Test.Logger) as Boolean {
    // The question still on top (or the watch not saying): the countdown closes the app as it said
    var t = ConversationTests.setUp(true);
    Application.Properties.setValue("listenOnOpen", false);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    var idle = new FakeIdleClose(c.method(:onIdleWarning));
    idle.onTick = c.method(:onCountdownTick);
    c.idle = idle;
    c.exitQuestionGone = new QuestionOnTop().method(:isGone);
    ConversationTests.open(c, client);
    idle.onWarning();
    for (var i = 0; i < IDLE_COUNTDOWN_MS / 1000; i++) {
        idle.onCountdown();
    }
    Test.assert(idle.exited);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function theExitQuestionGoneBackToTheMenuIsNo(logger as Test.Logger) as Boolean {
    // "Exit?" over our menu (its limit ran out), BACK: the question gone with no answer is "No" - the menu stays,
    // with its limit again, and the app does not close 10 s later (seen on the fēnix 8)
    var t = ConversationTests.setUp(true);
    Application.Properties.setValue("listenOnOpen", false);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    var idle = new FakeIdleClose(c.method(:onIdleWarning));
    idle.onTick = c.method(:onCountdownTick);
    c.idle = idle;
    var onTop = new QuestionOnTop();
    c.exitQuestionGone = onTop.method(:isGone);
    ConversationTests.open(c, client);
    c.onCovered();
    idle.onMenuIdle();
    Test.assert(idle.armed);
    idle.onWarning();
    onTop.gone = true;
    for (var i = 0; i < IDLE_COUNTDOWN_MS / 1000; i++) {
        idle.onCountdown();
    }
    Test.assert(!idle.exited);
    Test.assert(!c.askingExit());
    Test.assert(idle.menu);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function awayTheExitQuestionCountsToTheEnd(logger as Test.Logger) as Boolean {
    // Away (the system told it), "Exit?" put up: what the watch says is on top is not asked - BACK cannot be pressed
    // there, and a question it did not put up while away would read as gone: the countdown closes the app
    var t = ConversationTests.setUp(true);
    Application.Properties.setValue("listenOnOpen", false);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    var idle = new FakeIdleClose(c.method(:onIdleWarning));
    idle.onTick = c.method(:onCountdownTick);
    c.idle = idle;
    var onTop = new QuestionOnTop();
    onTop.gone = true;
    c.exitQuestionGone = onTop.method(:isGone);
    ConversationTests.open(c, client);
    c.onCovered();
    c.onBackground();
    idle.onWarning();
    for (var i = 0; i < IDLE_COUNTDOWN_MS / 1000; i++) {
        idle.onCountdown();
    }
    Test.assert(idle.exited);
    ConversationTests.tearDown(c);
    return true;
}
