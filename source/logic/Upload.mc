// SPDX-License-Identifier: Apache-2.0
import Toybox.Lang;

//! The command's audio on its way to Home Assistant: what the microphone gave, how much of it went,
//! the chunk requests still on their way, a lost one sent again. It decides nothing: the conversation
//! says when to send - "final" only through `sendFinal`, which it calls only in the ways of rule 8 (START,
//! the listening cap, the empty "final" after "recognizing") - and what an answer means. No timer of its
//! own: the conversation's ticks call `check`.
class Upload {

    private var _client as HaClient;
    private var _inFlightMax as Number;
    private var _tries as Number;
    private var _answerMs as Number;
    private var _onAnswer as Method(request as ChunkRequest, result as Result) as Void;
    private var _session as String = "";
    private var _textOnly as Boolean = false;
    private var _audio as ByteArray = []b;
    private var _sent as Number = 0;
    private var _inFlight as Array<ChunkRequest> = [] as Array<ChunkRequest>;

    function initialize(client as HaClient, inFlightMax as Number, tries as Number, answerMs as Number,
            onAnswer as Method(request as ChunkRequest, result as Result) as Void) {
        _client = client;
        _inFlightMax = inFlightMax;
        _tries = tries;
        _answerMs = answerMs;
        _onAnswer = onAnswer;
    }

    //! A new command: its session and reply mode (the first chunk carries it)
    function begin(session as String, textOnly as Boolean) as Void {
        stop();
        _session = session;
        _textOnly = textOnly;
    }

    //! Nothing more goes: what is on its way is abandoned (its late answer reaches nothing), the
    //! recording is dropped
    function stop() as Void {
        for (var i = 0; i < _inFlight.size(); i++) {
            _inFlight[i].abandoned = true;
        }
        _inFlight = [] as Array<ChunkRequest>;
        _audio = []b;
        _sent = 0;
    }

    function hasAudio() as Boolean {
        return _audio.size() > 0;
    }

    function sentAny() as Boolean {
        return _sent > 0;
    }

    function add(data as ByteArray) as Void {
        _audio.addAll(data);
    }

    //! What came since the last chunk, as a chunk that is not "final" - up to the limit of requests on
    //! their way; what comes meanwhile goes with the next one
    function sendNext() as Void {
        if (_inFlight.size() >= _inFlightMax || _audio.size() <= _sent) {
            return;
        }
        sendFrom(false);
    }

    //! The rest with "final" - only when the conversation says so; past the chunks still on their way
    //! (the integration closes the input once everything up to its end is in), one at a time
    function sendFinal() as Void {
        for (var i = 0; i < _inFlight.size(); i++) {
            if (_inFlight[i].final) {
                return;
            }
        }
        sendFrom(true);
    }

    //! A chunk that did not arrive goes again while tries are left - the same chunk, "final" only if it
    //! was; true when it went
    function resend(request as ChunkRequest) as Boolean {
        if (request.tries >= _tries) {
            return false;
        }
        send(request.next());
        return true;
    }

    //! From the ticks (`now` from the caller, so the tests need not wait): a request without an answer
    //! for its time counts as lost and goes again; false when it had no tries left
    function check(now as Number) as Boolean {
        for (var i = 0; i < _inFlight.size(); i++) {
            var request = _inFlight[i];
            if (now - request.sentAt > _answerMs) {
                request.abandoned = true;
                _inFlight.remove(request);
                return resend(request);
            }
        }
        return true;
    }

    function onChunkAnswer(request as ChunkRequest, result as Result) as Void {
        _inFlight.remove(request);
        _onAnswer.invoke(request, result);
    }

    private function sendFrom(final as Boolean) as Void {
        var offset = _sent;
        _sent = _audio.size();
        send(new ChunkRequest(offset, _sent - offset, final, 1, method(:onChunkAnswer)));
    }

    private function send(request as ChunkRequest) as Void {
        _inFlight.add(request);
        _client.sendChunk(_session, request.offset, _audio.slice(request.offset, request.offset + request.size),
            _textOnly && request.offset == 0, request.final, request.method(:onResult), request.method(:wanted));
    }
}
