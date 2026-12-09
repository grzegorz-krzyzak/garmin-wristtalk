// SPDX-License-Identifier: Apache-2.0
import Toybox.Lang;
import Toybox.System;

enum CancelAnswer {
    CANCEL_DONE,            // Home Assistant stopped the command
    CANCEL_TOO_LATE,        // the agent had it already: it runs, its reply follows
    CANCEL_NOT_CONFIRMED    // no answer in time, or one that says neither
}

//! The cancel of one command (protocol 7): asks Home Assistant, sends again after a failure while
//! there is time, and gives one answer to the conversation - which decides what the screen says.
//! No timer of its own: the conversation's ticks call `check`, as they run while a cancel waits.
class Cancel {

    private var _client as HaClient;
    private var _confirmMs as Number;
    private var _retryMs as Number;
    private var _onAnswer as Method(answer as CancelAnswer, heard as String) as Void;
    private var _request as AnswerRequest?;
    private var _session as String = "";
    private var _until as Number = 0;     // 0: no cancel going on
    private var _retryAt as Number = 0;   // 0: nothing to send again

    function initialize(client as HaClient, confirmMs as Number, retryMs as Number,
            onAnswer as Method(answer as CancelAnswer, heard as String) as Void) {
        _client = client;
        _confirmMs = confirmMs;
        _retryMs = retryMs;
        _onAnswer = onAnswer;
    }

    function start(session as String) as Void {
        _session = session;
        _until = System.getTimer() + _confirmMs;
        _retryAt = 0;
        send();
    }

    //! Waiting for the answer
    function active() as Boolean {
        return _until > 0;
    }

    //! Also after a failure, within the limit: the integration answers a repeated cancel the same way
    function send() as Void {
        if (_until == 0) {
            return;
        }
        _retryAt = 0;
        abandon();
        var request = new AnswerRequest(method(:onResult));
        _request = request;
        _client.cancel(_session, request.method(:onResult));
    }

    function onResult(result as Result) as Void {
        _request = null;
        if (_until == 0) {
            return;
        }
        if (!result.ok()) {
            var now = System.getTimer();
            if (now + _retryMs < _until) {
                _retryAt = now + _retryMs;
            } else {
                finish(CANCEL_NOT_CONFIRMED, "");
            }
            return;
        }
        var answer = result.text("state");
        if (answer.equals("cancelled")) {
            finish(CANCEL_DONE, "");
        } else if (answer.equals("too_late")) {
            finish(CANCEL_TOO_LATE, result.text("heard"));
        } else {
            finish(CANCEL_NOT_CONFIRMED, "");
        }
    }

    //! From the ticks (`now` from the caller, so the tests need not wait): no answer in time, or
    //! the moment to send again after a failure
    function check(now as Number) as Void {
        if (_until == 0) {
            return;
        }
        if (now >= _until) {
            finish(CANCEL_NOT_CONFIRMED, "");
        } else if (_retryAt > 0 && now >= _retryAt) {
            send();
        }
    }

    //! Over (answered, given up, or a new command): its late answer reaches nothing
    function end() as Void {
        abandon();
        _until = 0;
        _retryAt = 0;
    }

    private function finish(answer as CancelAnswer, heard as String) as Void {
        end();
        _onAnswer.invoke(answer, heard);
    }

    private function abandon() as Void {
        if (_request != null) {
            (_request as AnswerRequest).abandoned = true;
            _request = null;
        }
    }
}
