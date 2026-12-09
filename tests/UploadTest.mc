// SPDX-License-Identifier: Apache-2.0
import Toybox.Communications;
import Toybox.Lang;
import Toybox.System;
import Toybox.Test;

// The command's audio on its way. "final" means "run it" to the integration: Upload sends it only when
// the conversation calls sendFinal - none of its own ways (a chunk, a resend, an abandoned chunk, a
// network error, the requests in flight full) turns a chunk into "final".

(:test)
class UploadAnswers {

    var requests as Array<ChunkRequest> = [] as Array<ChunkRequest>;
    var results as Array<Result> = [] as Array<Result>;

    function initialize() {
    }

    function onAnswer(request as ChunkRequest, result as Result) as Void {
        requests.add(request);
        results.add(result);
    }
}

(:test)
function noWayOfUploadButSendFinalSendsFinal(logger as Test.Logger) as Boolean {
    var client = new FakeClient();
    var got = new UploadAnswers();
    var upload = new Upload(client, 2, 3, 10000, got.method(:onAnswer));
    upload.begin("s1", false);
    // Chunks up to the limit in flight; more audio waits for the next one
    upload.add([1, 2]b);
    upload.sendNext();
    upload.add([3]b);
    upload.sendNext();
    upload.add([4]b);
    upload.sendNext();
    Test.assertEqual(client.pending.size(), 2);
    Test.assertEqual(client.finals, 0);
    // A network error: handed to the conversation, nothing sent by itself
    client.answer(RESULT_ERROR, -101, null);
    Test.assertEqual(got.results.size(), 1);
    Test.assertEqual(client.pending.size(), 1);
    // The conversation sends the lost chunk again: the same chunk, not "final"
    Test.assert(upload.resend(got.requests[0]));
    Test.assertEqual(client.lastChunk[3], false);
    // No answer in time: sent again from the ticks, not "final"
    Test.assert(upload.check(System.getTimer() + 10001));
    Test.assertEqual(client.lastChunk[3], false);
    Test.assertEqual(client.finals, 0);
    // Stopped: what was on its way is abandoned - its late answer reaches nothing, nothing goes
    var answered = got.results.size();
    var calls = client.calls.size();
    upload.stop();
    while (client.pending.size() > 0) {
        client.answer(RESULT_OK, 200, { "state" => "listening" });
    }
    upload.sendNext();
    Test.assertEqual(got.results.size(), answered);
    Test.assertEqual(client.calls.size(), calls);
    Test.assertEqual(client.finals, 0);
    return true;
}

(:test)
function sendFinalSendsTheRestOnceAndItsResendStaysFinal(logger as Test.Logger) as Boolean {
    var client = new FakeClient();
    var got = new UploadAnswers();
    var upload = new Upload(client, 2, 3, 10000, got.method(:onAnswer));
    upload.begin("s1", true);
    upload.add([1, 2, 3]b);
    upload.sendNext();
    // The first chunk carries the reply mode
    Test.assertEqual(client.lastChunk[2], true);
    upload.add([4, 5]b);
    upload.sendFinal();
    Test.assertEqual(client.finals, 1);
    Test.assertEqual(client.lastChunk[0], 3);
    Test.assertEqual(client.lastChunk[1], 2);
    // One "final" at a time
    upload.sendFinal();
    Test.assertEqual(client.finals, 1);
    // Lost: the conversation sends it again - the same decision, so "final" again; after the last try
    // there is nothing left to send
    client.answerLast(RESULT_TIMEOUT, -2, null);
    var lostFinal = got.requests[got.requests.size() - 1];
    Test.assert(lostFinal.final);
    Test.assert(upload.resend(lostFinal));
    Test.assertEqual(client.finals, 2);
    client.answerLast(RESULT_TIMEOUT, -2, null);
    Test.assert(upload.resend(got.requests[got.requests.size() - 1]));
    client.answerLast(RESULT_TIMEOUT, -2, null);
    Test.assert(!upload.resend(got.requests[got.requests.size() - 1]));
    Test.assertEqual(client.finals, 3);
    return true;
}

//! The phone for the real client: keeps the callback of the last request, counts what was sent
(:test)
class ChunkPhone {

    var sends as Number = 0;
    var callback as Method(code as Number, data as Dictionary or String or ByteArray or Null) as Void or Null = null;

    function initialize() {
    }

    function send(url as String, params as Dictionary<Object, Object>?, options as Dictionary,
            callback as Method(code as Number, data as Dictionary or String or ByteArray or Null) as Void) as Void {
        sends++;
        self.callback = callback;
    }

    function timeOut() as Void {
        (callback as Method(code as Number, data as Dictionary or String or ByteArray or Null) as Void)
            .invoke(Communications.NETWORK_REQUEST_TIMED_OUT, null);
    }
}

(:test)
function aChunkTimingOutIsSentAgainUnlessAbandoned(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(true);
    var phone = new ChunkPhone();
    var client = new HaClient(Settings.APP_VERSION);
    client.transport = phone.method(:send);
    var got = new UploadAnswers();
    var upload = new Upload(client, 2, 3, 10000, got.method(:onAnswer));
    // Still wanted: a timeout is sent once more by the connection itself
    upload.begin("s1", false);
    upload.add([1]b);
    upload.sendNext();
    Test.assertEqual(phone.sends, 1);
    phone.timeOut();
    Test.assertEqual(phone.sends, 2);
    // Abandoned (the command is heard, stopped or replaced): nothing more goes for it, and its late
    // answer reaches nothing
    upload.begin("s2", false);
    upload.add([2]b);
    upload.sendNext();
    var sends = phone.sends;
    var answered = got.results.size();
    upload.stop();
    phone.timeOut();
    Test.assertEqual(phone.sends, sends);
    Test.assertEqual(got.results.size(), answered);
    ConversationTests.tearDown(t[0] as Conversation);
    return true;
}

(:test)
function closingTheAppDropsTheRequestsOnTheirWay(logger as Test.Logger) as Boolean {
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    c.onAudioData([1]b);
    c.shutdown();
    Test.assertEqual(client.last(), "cancelAll");
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function aChunkRefusedWithA4xxIsNotSentAgainOneLostOnTheWayIs(logger as Test.Logger) as Boolean {
    // Refused by Home Assistant (a 4xx without its own meaning): sending it again gives the same - an
    // error at once
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    c.onAudioData([1]b);
    var chunks = client.calls.size();
    client.answerLast(HaClient.classify(400, null), 400, null);
    Test.assertEqual(client.calls.size(), chunks);
    Test.assertEqual(c.state, STATE_ERROR);
    ConversationTests.tearDown(c);
    // Lost on the way through the phone (its queue full): the same chunk again
    t = ConversationTests.setUp(true);
    c = t[0] as Conversation;
    client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    c.onAudioData([1]b);
    chunks = client.calls.size();
    client.answerLast(HaClient.classify(Communications.BLE_QUEUE_FULL, null), Communications.BLE_QUEUE_FULL, null);
    Test.assertEqual(client.calls.size(), chunks + 1);
    Test.assertEqual(client.last(), "chunk");
    Test.assertEqual(c.state, STATE_LISTENING);
    ConversationTests.tearDown(c);
    return true;
}

(:test)
function lostOnTheWayIsToldApartFromARefusal(logger as Test.Logger) as Boolean {
    Test.assertEqual(HaClient.classify(Communications.BLE_QUEUE_FULL, null), RESULT_LOST);
    Test.assertEqual(HaClient.classify(Communications.REQUEST_CONNECTION_DROPPED, null), RESULT_LOST);
    Test.assertEqual(HaClient.classify(Communications.UNKNOWN_ERROR, null), RESULT_LOST);
    Test.assertEqual(HaClient.classify(Communications.NETWORK_RESPONSE_TOO_LARGE, null), RESULT_ERROR);
    Test.assertEqual(HaClient.classify(Communications.REQUEST_CANCELLED, null), RESULT_ERROR);
    Test.assertEqual(HaClient.classify(400, null), RESULT_ERROR);
    Test.assertEqual(HaClient.classify(418, null), RESULT_ERROR);
    // Their own meanings stay
    Test.assertEqual(HaClient.classify(Communications.NETWORK_REQUEST_TIMED_OUT, null), RESULT_TIMEOUT);
    Test.assertEqual(HaClient.classify(Communications.BLE_CONNECTION_UNAVAILABLE, null), RESULT_NO_PHONE);
    Test.assertEqual(HaClient.classify(Communications.SECURE_CONNECTION_REQUIRED, null), RESULT_HTTPS);
    return true;
}

(:test)
function closingGivesUpTheReplyPollAndTheCancel(logger as Test.Logger) as Boolean {
    // The reply poll on its way when the app closes: its late answer changes nothing
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    var client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    c.onAudioData([1]b);
    client.answerLast(RESULT_OK, 200, { "state" => "heard", "heard" => "a" });
    c.shutdown();
    client.answerLast(RESULT_OK, 200, { "reply" => "b", "audio" => false });
    Test.assertEqual(c.reply, "");
    ConversationTests.tearDown(c);
    // The cancel on its way: its late answer says nothing
    t = ConversationTests.setUp(true);
    c = t[0] as Conversation;
    client = t[1] as FakeClient;
    ConversationTests.open(c, client);
    c.onAudioData([1]b);
    c.onBack();
    var popup = c.popup;
    c.shutdown();
    client.answerLast(RESULT_OK, 200, { "state" => "cancelled" });
    Test.assertEqual(c.popup, popup);
    ConversationTests.tearDown(c);
    return true;
}
