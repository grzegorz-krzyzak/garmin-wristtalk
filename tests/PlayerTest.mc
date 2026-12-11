// SPDX-License-Identifier: Apache-2.0
import Toybox.Audio;
import Toybox.Lang;
import Toybox.Test;

//! The watch's audio output in the tests: records the calls, and refuses (throws) the one named in `refuse`
//! - as a watch may refuse any of them
class FakeAudio extends AudioOut {

    //! "register", "release" (the handler let go), "volume", "play", "stop"; "" refuses nothing
    var refuse as String = "";
    var handler as Object? = null;
    var plays as Number = 0;
    var stops as Number = 0;

    function initialize() {
        AudioOut.initialize();
    }

    private function check(call as String) as Void {
        if (refuse.equals(call)) {
            throw new Lang.Exception();
        }
    }

    function onState(callback as Null or Method(state as Audio.Output.PlaybackState) as Void) as Void {
        check(callback == null ? "release" : "register");
        handler = callback;
    }

    function setVolume(volume as Number) as Void {
        check("volume");
    }

    function play(audio as Audio.Output.AudioSource) as Void {
        check("play");
        plays++;
    }

    function stop() as Void {
        check("stop");
        stops++;
    }

    function pause() as Void {
    }

    function resume() as Void {
    }

    function position() as Number {
        return 0;
    }
}

//! A stream whose player takes nothing (`full`) or refuses the bytes (`refusing`) - the system's own call,
//! reaching no catch of the app
class RefusingSource extends VoiceSource {

    var full as Boolean = false;
    var refusing as Boolean = false;

    function initialize(buffer as Number, onError as Method(source as VoiceSource) as Void) {
        VoiceSource.initialize(buffer, onError);
    }

    function take(buffer as ByteArray) as Number {
        if (refusing) {
            throw new Lang.Exception();
        }
        return full ? 0 : buffer.size();
    }
}

//! The player with the fake output and refusing streams, every stream kept for the test
class TestPlayer extends Player {

    var sources as Array<RefusingSource> = [] as Array<RefusingSource>;

    function initialize(audio as FakeAudio) {
        Player.initialize();
        out = audio;
    }

    function newSource() as VoiceSource {
        var source = new RefusingSource(BUFFER, method(:onSourceError));
        sources.add(source);
        return source;
    }
}

//! The voice's end as the player reports it
class PlayerDone {

    var results as Array<Boolean> = [] as Array<Boolean>;

    function initialize() {
    }

    function done(ok as Boolean) as Void {
        results.add(ok);
    }
}

(:test)
function aStartTheWatchRefusesLeavesNothingBehind(logger as Test.Logger) as Boolean {
    // start's catch: any call refused - no voice, the reply text stays, and the state handler is let go (it
    // would keep the voice reachable)
    var calls = ["register", "volume", "play"];
    for (var i = 0; i < calls.size(); i++) {
        var audio = new FakeAudio();
        audio.refuse = calls[i];
        var player = new TestPlayer(audio);
        var done = new PlayerDone();
        Test.assert(!player.start([1, 2]b, 70, false, done.method(:done)));
        Test.assert(audio.handler == null);
        Test.assertEqual(player.position(), 0);
        Test.assertEqual(done.results.size(), 0);
    }
    return true;
}

(:test)
function aRefusalWhileHandingTheStreamOverEndsTheVoiceAsFailed(logger as Test.Logger) as Boolean {
    // onReadyForData is the system's call: a refusal there reaches no catch of the app - the stream reports it,
    // the sound stops and the voice ends as failed, once
    var audio = new FakeAudio();
    var player = new TestPlayer(audio);
    var done = new PlayerDone();
    Test.assert(player.start([1, 2]b, 70, false, done.method(:done)));
    var source = player.sources[0];
    source.full = true;
    player.add([3, 4]b);  // waits: the player takes nothing now
    source.full = false;
    source.refusing = true;
    source.onReadyForData(100);
    Test.assertEqual(done.results.size(), 1);
    Test.assert(!done.results[0]);
    Test.assertEqual(audio.stops, 1);
    Test.assert(audio.handler == null);
    return true;
}

(:test)
function aReplacedStreamsLateErrorDoesNotStopTheNextOne(logger as Test.Logger) as Boolean {
    // Only the current stream's error counts: the stream before a restart may report its error late
    var audio = new FakeAudio();
    var player = new TestPlayer(audio);
    var done = new PlayerDone();
    Test.assert(player.start([1, 2]b, 70, false, done.method(:done)));
    player.restart([1, 2, 3]b);
    Test.assertEqual(player.sources.size(), 2);
    var stops = audio.stops;
    player.onSourceError(player.sources[0]);
    Test.assertEqual(done.results.size(), 0);
    Test.assertEqual(audio.stops, stops);
    player.onSourceError(player.sources[1]);
    Test.assertEqual(done.results.size(), 1);
    Test.assert(!done.results[0]);
    return true;
}

(:test)
function lettingGoTheWatchRefusesIsHarmless(logger as Test.Logger) as Boolean {
    // release(): the audio system already refusing - stopping the voice must not throw
    var audio = new FakeAudio();
    var player = new TestPlayer(audio);
    var done = new PlayerDone();
    Test.assert(player.start([1, 2]b, 70, false, done.method(:done)));
    audio.refuse = "release";
    player.stop();
    Test.assertEqual(audio.stops, 1);
    Test.assertEqual(player.position(), 0);
    return true;
}

(:test)
function theVoicesEndLetsItsHandlerGo(logger as Test.Logger) as Boolean {
    // Played to the end: reported once, and nothing of the voice stays reachable through the handler
    var audio = new FakeAudio();
    var player = new TestPlayer(audio);
    var done = new PlayerDone();
    Test.assert(player.start([1, 2]b, 70, false, done.method(:done)));
    Test.assert(audio.handler != null);
    player.onState(Audio.Output.PLAYBACK_STOPPED);
    Test.assertEqual(done.results.size(), 1);
    Test.assert(done.results[0]);
    Test.assert(audio.handler == null);
    return true;
}
