// SPDX-License-Identifier: Apache-2.0
import Toybox.Application;
import Toybox.Lang;
import Toybox.System;
import Toybox.Test;

//! A phone that keeps what the app sent, answers later
(:test)
class HeaderPhone {

    var options as Array<Dictionary> = [] as Array<Dictionary>;
    var callbacks as Array = [];

    function initialize() {
    }

    function send(url as String, params as Dictionary<Object, Object>?, options as Dictionary,
            callback as Method(code as Number, data as Dictionary or String or ByteArray or Null) as Void) as Void {
        self.options.add(options);
        callbacks.add(callback);
    }

    function headers(i as Number) as Dictionary {
        return options[i][:headers] as Dictionary;
    }
}

(:test)
module TimingTests {

    var savedUrl as Application.PropertyValueType? = null;

    function client(phone as HeaderPhone) as HaClient {
        savedUrl = Application.Properties.getValue("houseUrl");
        Application.Properties.setValue("houseUrl", "https://home.example.org");
        WatchClock.forget();
        WatchClock.lastSec = null;
        var client = new HaClient("test");
        client.transport = phone.method(:send);
        return client;
    }

    function tearDown() as Void {
        if (savedUrl != null) {
            Application.Properties.setValue("houseUrl", savedUrl);
        }
        WatchClock.forget();
        WatchClock.lastSec = null;
    }
}

(:test)
function theClockIsTiedToTheChangeOfASecond(logger as Test.Logger) as Boolean {
    WatchClock.forget();
    WatchClock.lastSec = null;
    WatchClock.lookAt(1000, 500);
    WatchClock.lookAt(1150, 500);
    Test.assert(WatchClock.ms(1150) == null);  // no change of a second seen yet
    WatchClock.lookAt(1250, 501);              // the second began between 1150 and 1250
    Test.assertEqual(WatchClock.ms(1300), 501000l + 100);
    // A narrower gap later ties it closer
    WatchClock.lookAt(2230, 502);
    WatchClock.lookAt(2250, 502);
    WatchClock.lookAt(2260, 503);
    Test.assertEqual(WatchClock.ms(2260), 503000l + 5);
    WatchClock.forget();
    WatchClock.lastSec = null;
    return true;
}

(:test)
function aWideGapOrAClockSetAnewSendsNoClock(logger as Test.Logger) as Boolean {
    WatchClock.forget();
    WatchClock.lastSec = null;
    WatchClock.lookAt(0, 100);
    WatchClock.lookAt(900, 101);               // 900 ms between the looks: too far apart
    Test.assert(WatchClock.ms(900) == null);
    WatchClock.lookAt(1000, 101);
    WatchClock.lookAt(1100, 102);
    Test.assert(WatchClock.ms(1100) != null);
    WatchClock.lookAt(1200, 160);              // the phone set the clock: the tie is dropped
    Test.assert(WatchClock.ms(1200) == null);
    WatchClock.forget();
    WatchClock.lastSec = null;
    return true;
}

(:test)
function aCommandsRequestsCarryItsTiming(logger as Test.Logger) as Boolean {
    var phone = new HeaderPhone();
    var client = TimingTests.client(phone);
    var box = new ResultBox();
    var timing = new CommandTiming(System.getTimer() - 1500);
    timing.endMs = 1200;
    client.timing = timing;
    client.sendChunk("s1", 0, [1]b, false, false, box.method(:done), null);
    client.sendChunk("s1", 1, []b, false, true, box.method(:done), null);
    client.reply("s1", box.method(:done));
    client.cancel("s1", box.method(:done));
    client.audioPiece("s1", 0, box.method(:done));
    for (var i = 0; i < 5; i++) {
        var ms = (phone.headers(i)["X-WT-Ms"] as String).toNumber() as Number;
        Test.assert(ms >= 1500 && ms < 1600);
    }
    Test.assert(phone.headers(0)["X-WT-End-Ms"] == null);  // only "final" says when listening ended
    Test.assertEqual(phone.headers(1)["X-WT-End-Ms"], "1200");
    Test.assert(phone.headers(0)["X-WT-Rtt"] == null);     // no answer yet
    // An answer: the next request says how long the round trip took
    (phone.callbacks[0] as Method).invoke(200, { "state" => "listening" });
    Test.assertEqual(box.kind, RESULT_OK);
    client.sendChunk("s1", 1, [2]b, false, false, box.method(:done), null);
    Test.assert(phone.headers(5)["X-WT-Rtt"] != null);
    TimingTests.tearDown();
    return true;
}

(:test)
function otherRequestsAndNoCommandCarryNoTiming(logger as Test.Logger) as Boolean {
    var phone = new HeaderPhone();
    var client = TimingTests.client(phone);
    var box = new ResultBox();
    client.sendChunk("s1", 0, [1]b, false, false, box.method(:done), null);  // no command's timing set
    client.timing = new CommandTiming(System.getTimer());
    client.ping(box.method(:done));
    client.pollPairing("p1", box.method(:done));
    for (var i = 0; i < 3; i++) {
        Test.assert(phone.headers(i)["X-WT-Ms"] == null);
    }
    TimingTests.tearDown();
    return true;
}

(:test)
function startAndItsEndArePutInTheTiming(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    var timing = client.timing as CommandTiming;
    Test.assertEqual(timing.endMs, -1);
    c.onAudioData([1]b);
    c.onSelect();  // START ends listening
    Test.assert(timing.endMs >= 0);
    // The next command has its own
    client.answer(RESULT_OK, 200, { "state" => "heard", "heard" => "x" });
    client.answer(RESULT_OK, 200, { "state" => "heard", "heard" => "x" });
    client.answer(RESULT_OK, 200, { "reply" => "y", "audio" => false });
    c.onSelect();
    Test.assert(client.timing != timing);
    ConversationTests.tearDown(c);
    return true;
}
