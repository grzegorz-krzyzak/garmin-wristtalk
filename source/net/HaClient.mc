// SPDX-License-Identifier: Apache-2.0
import Toybox.Communications;
import Toybox.Lang;
import Toybox.System;

//! What a request ended with, in plain kinds the logic can act on
enum ResultKind {
    RESULT_OK,
    RESULT_WAITING,           // 202 - nothing new of the reply's voice yet: ask again
    RESULT_UNAUTHORIZED,      // 401 - the key was rejected: pair again
    RESULT_PAIRING_CLOSED,    // 403 - "Add watch" is not open in Home Assistant
    RESULT_NOT_FOUND,         // 404
    RESULT_BUSY,              // 409
    RESULT_EXPIRED,           // 410 - the pairing ended; the voice stopped (cut, or past its end)
    RESULT_TOO_LARGE,         // 413
    RESULT_TOO_MANY,          // 429
    RESULT_STT_FAILED,        // 424 - speech recognition failed a third time in a row
    RESULT_UPDATE_APP,        // 426: the app's protocol is too old
    RESULT_UPDATE_INTEGRATION, // 501: the integration's protocol is too old
    RESULT_NOT_READY,         // 503 - Home Assistant cannot take it now (reloading, starting, the
                              // pipeline or ffmpeg failing): the key stays, START tries again
    RESULT_SERVER,            // other 5xx
    RESULT_NO_PHONE,          // Bluetooth to the phone
    RESULT_TIMEOUT,
    RESULT_LOST,              // lost on the way through the phone (its queue full, the connection dropped):
                              // the same request may go through again
    RESULT_HTTPS,             // -1001: the address must be https://
    RESULT_NO_ADDRESS,        // nothing set in the Connect IQ app
    RESULT_ERROR
}

class Result {

    var kind as ResultKind;
    var code as Number;
    var data as Dictionary or ByteArray or Null;

    function initialize(kind as ResultKind, code as Number, data as Dictionary or ByteArray or Null) {
        self.kind = kind;
        self.code = code;
        self.data = data;
    }

    function ok() as Boolean {
        return kind == RESULT_OK;
    }

    //! A string field of a JSON reply, "" when missing
    function text(key as String) as String {
        var value = data instanceof Dictionary ? (data as Dictionary)[key] : null;
        return value instanceof String ? value : "";
    }

    //! Whether a JSON reply has the field at all
    function hasField(key as String) as Boolean {
        return data instanceof Dictionary && (data as Dictionary).hasKey(key);
    }

    function flag(key as String) as Boolean {
        var value = data instanceof Dictionary ? (data as Dictionary)[key] : null;
        return value instanceof Boolean ? value as Boolean : false;
    }
}

//! Connection to Home Assistant - the WristTalk integration's protocol v1. Knows nothing about the
//! screen or the conversation; every request ends in one callback with a Result.
class HaClient {

    // Raised with the integration on every change one side sends or expects: 2: waits within 4 s,
    // audio 202, a timed-out request repeated; 3: POST repair - "Pair again" from the menu; 4: "final"
    // at once; 5: "recognizing"; 6: the voice in pieces while it is made; 7: cancel (BACK)
    const PROTOCOL = "7";
    const API = "/api/wristtalk/v1/";

    private var _app as String;
    //! The current command's timing, set by the logic at START: its requests carry it
    var timing as CommandTiming? = null;
    //! The unit tests' phone; null - Connect IQ's own
    var transport as Method(url as String, params as Dictionary<Object, Object>?, options as Dictionary,
        callback as Method(code as Number, data as Dictionary or String or ByteArray or Null) as Void) as Void or Null = null;

    function initialize(appVersion as String) {
        _app = appVersion;
    }

    //! Not repeated on a timeout: each call starts a new pairing with a new code
    function pair(info as Dictionary<Object, Object>, done as Method(result as Result) as Void) as Void {
        jsonPost("pair", info, null, done, false);
    }

    function pollPairing(pairId as String, done as Method(result as Result) as Void) as Void {
        jsonPost("pair/" + pairId, {} as Dictionary<Object, Object>, null, done, true);
    }

    function ping(done as Method(result as Result) as Void) as Void {
        jsonPost("ping", {} as Dictionary<Object, Object>, Settings.key(), done, true);
    }

    //! "Pair again": with the key, before the watch drops it - Home Assistant revokes it
    function repair(done as Method(result as Result) as Void) as Void {
        jsonPost("repair", {} as Dictionary<Object, Object>, Settings.key(), done, true);
    }

    //! A chunk of the command at its byte offset; textOnly matters on the first chunk, final = START.
    //! `wanted`: asked before a timeout is sent again - a chunk its command gave up goes no more (null:
    //! always wanted)
    function sendChunk(session as String, offset as Number, audio as ByteArray, textOnly as Boolean,
            final as Boolean, done as Method(result as Result) as Void, wanted as (Method() as Boolean) or Null) as Void {
        var headers = buildHeaders(Settings.key());
        headers["Content-Type"] = "application/octet-stream";
        if (textOnly) {
            headers["X-WT-Text-Only"] = "1";
        }
        if (final) {
            headers["X-WT-Final"] = "1";
        }
        var answer = timed(headers, final, done);
        request("command/" + session + "/" + offset, {
            :method => Communications.HTTP_REQUEST_METHOD_POST,
            :headers => headers,
            :body => audio,
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON
        }, answer, null, true, wanted);
    }

    //! Closing the app: the requests still on their way are dropped - none answers into an app that
    //! has stopped, none goes again after a timeout
    function cancelAll() as Void {
        Communications.cancelAllRequests();
    }

    //! START: an empty chunk at offset 0 starts the command in Home Assistant before the microphone's
    //! first audio; the first real chunk comes at offset 0 as well (the integration takes both)
    function startCommand(session as String, textOnly as Boolean, done as Method(result as Result) as Void,
            wanted as (Method() as Boolean) or Null) as Void {
        sendChunk(session, 0, []b, textOnly, false, done, wanted);
    }

    //! The watch's cancel of a command (protocol 7, BACK): `cancelled` - nothing of it runs; `too_late` -
    //! the agent has it (with `heard`). The same answer when sent again, so a timeout repeats it
    function cancel(session as String, done as Method(result as Result) as Void) as Void {
        timedPost("cancel/" + session, done);
    }

    //! Long poll (4 s on the integration's side - longer does not come back through the phone):
    //! "waiting" means ask again
    function reply(session as String, done as Method(result as Result) as Void) as Void {
        timedPost("reply/" + session, done);
    }

    //! The reply's voice from `offset` while it is being made (protocol 6): whole Ogg pages - the
    //! first answer holds a few seconds of speech or the whole; RESULT_WAITING (202, after 4 s)
    //! when nothing new came; RESULT_EXPIRED (410) when it stopped; RESULT_NOT_FOUND (404): none
    function audioPiece(session as String, offset as Number, done as Method(result as Result) as Void) as Void {
        var headers = buildHeaders(Settings.key());
        var answer = timed(headers, false, done);
        request("audio/" + session + "/" + offset, {
            :method => Communications.HTTP_REQUEST_METHOD_GET,
            :headers => headers,
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_OCTET_STREAM
        }, answer, null, true, null);
    }

    // --- plumbing ---

    private function buildHeaders(key as String?) as Dictionary {
        var headers = { "X-WT-Protocol" => PROTOCOL, "X-WT-App" => _app } as Dictionary;
        if (key != null) {
            headers["X-WT-Key"] = key;
        }
        return headers;
    }

    //! A command's request: its timing in the headers, its round trip measured; as it is without one
    private function timed(headers as Dictionary, final as Boolean,
            done as Method(result as Result) as Void) as Method(result as Result) as Void {
        var commandTiming = timing;
        if (commandTiming == null) {
            return done;
        }
        var now = System.getTimer();
        commandTiming.addTo(headers, now, final);
        return new TimedAnswer(commandTiming, now, done).method(:onResult);
    }

    private function timedPost(path as String, done as Method(result as Result) as Void) as Void {
        var headers = buildHeaders(Settings.key());
        headers["Content-Type"] = Communications.REQUEST_CONTENT_TYPE_JSON;
        var answer = timed(headers, false, done);
        request(path, {
            :method => Communications.HTTP_REQUEST_METHOD_POST,
            :headers => headers,
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON
        }, answer, {} as Dictionary<Object, Object>, true, null);
    }

    private function jsonPost(path as String, body as Dictionary<Object, Object>, key as String?,
            done as Method(result as Result) as Void, repeatable as Boolean) as Void {
        var headers = buildHeaders(key);
        headers["Content-Type"] = Communications.REQUEST_CONTENT_TYPE_JSON;
        request(path, {
            :method => Communications.HTTP_REQUEST_METHOD_POST,
            :headers => headers,
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON
        }, done, body, repeatable, null);
    }

    //! repeatable: the same request may arrive twice (a chunk at its offset, a poll, the audio) - it
    //! is sent once more after a timeout, while `wanted` (if given) says so
    private function request(path as String, options as Dictionary, done as Method(result as Result) as Void,
            params as Dictionary<Object, Object>?, repeatable as Boolean, wanted as (Method() as Boolean) or Null) as Void {
        var base = Settings.houseUrl();
        if (base.length() == 0) {
            done.invoke(new Result(RESULT_NO_ADDRESS, 0, null));
            return;
        }
        // The key and the recording go only over HTTPS: the iPhone refuses http:// itself (-1001),
        // Android may not - the watch does not rely on the phone
        if (base.find("https://") != 0) {
            done.invoke(new Result(RESULT_HTTPS, Communications.SECURE_CONNECTION_REQUIRED, null));
            return;
        }
        // A handler object per request, not :context: without the phone Connect IQ calls the
        // callback at once with only the code and the data (on the fēnix 8 a three-argument
        // callback crashed the app with "Not Enough Arguments")
        var pending = new PendingRequest(base + API + path, params, options, done, repeatable ? 1 : 0);
        pending.transport = transport;
        pending.wanted = wanted;
        pending.send();
    }

    //! By the status alone: Connect IQ may drop the body of a status other than 200 (seen in the
    //! simulator for the chunk requests, binary body), so every case to tell apart has its own status
    static function classify(code as Number, body as Dictionary or ByteArray or Null) as ResultKind {
        if (code == 200) {
            return RESULT_OK;
        }
        switch (code) {
            case 202: return RESULT_WAITING;
            case 401: return RESULT_UNAUTHORIZED;
            case 403: return RESULT_PAIRING_CLOSED;
            case 404: return RESULT_NOT_FOUND;
            case 409: return RESULT_BUSY;
            case 410: return RESULT_EXPIRED;
            case 413: return RESULT_TOO_LARGE;
            case 429: return RESULT_TOO_MANY;
            case 424: return RESULT_STT_FAILED;
            case 426: return RESULT_UPDATE_APP;
            case 501: return RESULT_UPDATE_INTEGRATION;
            case 503: return RESULT_NOT_READY;
            case Communications.SECURE_CONNECTION_REQUIRED: return RESULT_HTTPS;
            case Communications.NETWORK_REQUEST_TIMED_OUT: return RESULT_TIMEOUT;
            case Communications.BLE_CONNECTION_UNAVAILABLE:
            case Communications.BLE_HOST_TIMEOUT:
            case Communications.BLE_SERVER_TIMEOUT:
            case Communications.BLE_NO_DATA:
                return RESULT_NO_PHONE;
            // The request itself is wrong, or what came back cannot be taken - sending it again gives
            // the same: an error at once
            case Communications.BLE_REQUEST_TOO_LARGE:
            case Communications.INVALID_HTTP_HEADER_FIELDS_IN_REQUEST:
            case Communications.INVALID_HTTP_BODY_IN_REQUEST:
            case Communications.INVALID_HTTP_METHOD_IN_REQUEST:
            case Communications.NETWORK_RESPONSE_TOO_LARGE:
            case Communications.STORAGE_FULL:
            case Communications.UNSUPPORTED_CONTENT_TYPE_IN_RESPONSE:
            case Communications.REQUEST_CANCELLED:
                return RESULT_ERROR;
        }
        // Any other code of the phone's path (negative, or 0) may pass on another try; a status from Home
        // Assistant without its own meaning above is its answer - a 4xx again would be the same
        if (code <= 0) {
            return RESULT_LOST;
        }
        return code >= 500 ? RESULT_SERVER : RESULT_ERROR;
    }
}

//! One request and its answer: the callback Connect IQ calls with the code and the data. A timeout
//! is sent again while retries are left - through the phone one failed with -300 after 0.9 s on
//! the fēnix 8 and the next request went through
class PendingRequest {

    private var _url as String;
    private var _params as Dictionary<Object, Object>?;
    private var _options as Dictionary;
    private var _done as Method(result as Result) as Void;
    private var _retries as Number;
    private var _sending as Boolean = false;
    private var _code as Number = 0;
    private var _data as Dictionary or String or ByteArray or Null = null;
    //! Asked before a timeout is sent again: false - the request's owner gave it up (null: always wanted)
    var wanted as (Method() as Boolean) or Null = null;
    //! The unit tests' phone; null - Connect IQ's own
    var transport as Method(url as String, params as Dictionary<Object, Object>?, options as Dictionary,
        callback as Method(code as Number, data as Dictionary or String or ByteArray or Null) as Void) as Void or Null = null;

    function initialize(url as String, params as Dictionary<Object, Object>?, options as Dictionary,
            done as Method(result as Result) as Void, retries as Number) {
        _url = url;
        _params = params;
        _options = options;
        _done = done;
        _retries = retries;
    }

    //! A handler object per request, not :context: without the phone Connect IQ calls the callback
    //! at once with only the code and the data (a three-argument callback crashed the app with "Not
    //! Enough Arguments" on the fēnix 8)
    function send() as Void {
        _sending = true;
        if (transport != null) {
            transport.invoke(_url, _params, _options, method(:onResponse));
        } else {
            Communications.makeWebRequest(_url, _params, _options as {
                :method as Communications.HttpRequestMethod, :headers as Dictionary,
                :body as String or ByteArray, :responseType as Communications.HttpResponseContentType
            }, method(:onResponse));
        }
        _sending = false;
    }

    function onResponse(code as Number, data as Dictionary or String or ByteArray or Null) as Void {
        if (_sending) {
            // Answered inside the send: on from the next tick (Deferred)
            _code = code;
            _data = data;
            Deferred.add(method(:deliver));
            return;
        }
        handle(code, data);
    }

    function deliver() as Void {
        var data = _data;
        _data = null;
        handle(_code, data);
    }

    private function handle(code as Number, data as Dictionary or String or ByteArray or Null) as Void {
        if (shouldRetry(code, _retries) && (wanted == null || (wanted as Method() as Boolean).invoke())) {
            _retries--;
            send();
            return;
        }
        var body = data instanceof Dictionary || data instanceof ByteArray ? data : null;
        _done.invoke(new Result(HaClient.classify(code, body), code, body));
    }

    static function shouldRetry(code as Number, retries as Number) as Boolean {
        return retries > 0 && code == Communications.NETWORK_REQUEST_TIMED_OUT;
    }
}

//! Answers Connect IQ gave while their request was still being sent (without the phone it answers
//! at once, inside makeWebRequest): handed on from the app's next tick, never from inside the send -
//! a request sent again from such an answer would nest in it, and the watch's stack is small
module Deferred {

    var queue as Array<Method() as Void> = [] as Array<Method() as Void>;
    //! Set by the app: starts its ticks, which call flush()
    var wake as Method() as Void or Null = null;

    function add(deliver as Method() as Void) as Void {
        queue.add(deliver);
        if (wake != null) {
            wake.invoke();
        }
    }

    function pending() as Boolean {
        return queue.size() > 0;
    }

    //! The app closing: nothing waits any more
    function clear() as Void {
        queue = [] as Array<Method() as Void>;
        wake = null;
    }

    //! The answers waiting now; one sent again meanwhile waits for the next tick
    function flush() as Void {
        var now = queue;
        queue = [] as Array<Method() as Void>;
        for (var i = 0; i < now.size(); i++) {
            now[i].invoke();
        }
    }
}
