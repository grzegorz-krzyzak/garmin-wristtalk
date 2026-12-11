// SPDX-License-Identifier: Apache-2.0
import Toybox.Audio;
import Toybox.Lang;
import Toybox.System;

//! The speaker: plays the reply's voice (Ogg/Opus 16 kHz mono) while it is still coming - a
//! streaming source takes the bytes as it has room. On the fēnix 8: an Ogg
//! cut anywhere plays; a source that runs dry stops for good without telling (no error, no state) -
//! `pause()` and `resume()` start it again from where it stopped; a new stream from a page works
//! too and repeats that page. Which to do and when the voice logic decides; this only plays.
class Player {

    const BUFFER = 8192;   // as tested on the watch
    // A stopped stream's "stopped" comes late - after the next one started (seen on the fēnix 8):
    // it is counted when the stream is replaced and that many "stopped" are taken for it

    //! The watch's audio output (a fake in the unit tests)
    var out as AudioOut = new AudioOut();

    private var _onDone as Method(ok as Boolean) as Void or Null;
    private var _source as VoiceSource?;
    private var _playing as Boolean = false;
    private var _replacedStops as Number = 0;
    private var _detached as Boolean = false;  // still playing, its end reaching nothing

    function initialize() {
    }

    //! Starts playing `data`; false when it cannot (the reply text stays). `whole`: that is all of
    //! it - played as one source (a stream ended before it started playing stays silent on the
    //! fēnix 8: a short reply fits the buffer whole); otherwise more comes
    //! with add, and finish() ends it. onDone(true): played to the end; onDone(false): the player failed
    function start(data as ByteArray, volume as Number, whole as Boolean,
            onDone as Method(ok as Boolean) as Void) as Boolean {
        if (!Capabilities.hasSpeaker()) {
            return false;
        }
        try {
            _onDone = onDone;
            // A detached voice's "stopped" may come after this one started: taken for that one
            _replacedStops = _detached ? 1 : 0;
            _detached = false;
            out.onState(method(:onState));
            out.setVolume(volume);
            if (whole) {
                playWhole(data);
            } else {
                play(data, false);
            }
        } catch (e) {
            _playing = false;
            _source = null;
            release();
            return false;
        }
        return true;
    }

    //! More of the voice
    function add(data as ByteArray) as Void {
        if (_source != null) {
            try {
                (_source as VoiceSource).add(data);
            } catch (e) {
                failed();
            }
        }
    }

    //! Nothing more comes: the source ends once the player has taken the rest
    function finish() as Void {
        if (_source != null) {
            try {
                (_source as VoiceSource).finish();
            } catch (e) {
                failed();
            }
        }
    }

    //! Where the playing is in the current stream (ms)
    function position() as Number {
        return _playing ? out.position() : 0;
    }

    function pause() as Void {
        if (_playing) {
            out.pause();
        }
    }

    function resume() as Void {
        if (_playing) {
            out.resume();
        }
    }

    //! A new stream in place of the current one (`data` begins with the header pages)
    function restart(data as ByteArray) as Void {
        if (!_playing) {
            return;
        }
        var finished = _source != null && (_source as VoiceSource).finishing;
        _replacedStops++;
        try {
            out.stop();
            play(data, finished);
        } catch (e) {
            failed();
        }
    }

    //! The watch refused the audio midway (a call threw): the sound stops and the voice ends as failed -
    //! not a crash of the app
    private function failed() as Void {
        var onDone = _onDone;
        _detached = false;
        release();
        _source = null;
        if (_playing) {
            _playing = false;
            try {
                out.stop();
            } catch (e) {
                // already refusing: nothing more to stop
            }
        }
        if (onDone != null) {
            (onDone as Method(ok as Boolean) as Void).invoke(false);
        }
    }

    //! The voice is over for the app (its net) but the sound plays on: its end reaches nothing
    function detach() as Void {
        _onDone = null;
        _detached = _playing;
    }

    function stop() as Void {
        _detached = false;
        release();
        _source = null;
        if (_playing) {
            _playing = false;
            out.stop();
        }
    }

    private function playWhole(data as ByteArray) as Void {
        var builder = new Audio.Output.DynamicAudioSourceBuilder({
            :format => VoiceSource.FORMAT
        });
        builder.append(data);
        _source = null;
        _playing = true;
        out.play(builder.complete());
    }

    private function play(data as ByteArray, finished as Boolean) as Void {
        var source = newSource();
        source.add(data);
        if (finished) {
            source.finish();
        }
        _source = source;
        _playing = true;
        out.play(source);
    }

    //! A stream for the voice (a test puts one in that refuses)
    function newSource() as VoiceSource {
        return new VoiceSource(BUFFER, method(:onSourceError));
    }

    //! The stream failed (its own error, or handing it data threw): the sound stops, the voice ends as failed -
    //! the current stream only: a replaced one's late error must not stop the stream after it
    function onSourceError(source as VoiceSource) as Void {
        if (source == _source) {
            failed();
        }
    }

    function onState(state as Audio.Output.PlaybackState) as Void {
        if (state == Audio.Output.PLAYBACK_STOPPED && _replacedStops > 0) {
            _replacedStops--;
            return;  // the replaced stream's own end (if it never comes, the voice's watchdog ends it)
        }
        if (state == Audio.Output.PLAYBACK_STOPPED || state == Audio.Output.PLAYBACK_ERROR) {
            end(state == Audio.Output.PLAYBACK_STOPPED);
        }
    }

    private function end(ok as Boolean) as Void {
        if (!_playing) {
            return;
        }
        _playing = false;
        _detached = false;
        _source = null;
        var onDone = _onDone;
        release();
        if (onDone != null) {
            (onDone as Method(ok as Boolean) as Void).invoke(ok);
        }
    }

    //! A finished voice is not kept reachable: the callback (its Voice and pages) and the state
    //! handler go
    private function release() as Void {
        _onDone = null;
        try {
            out.onState(null);
        } catch (e) {
            // the audio system already refusing: nothing more to let go
        }
    }
}

//! The voice's bytes waiting for the player: handed over as it has room
class VoiceSource extends Audio.Output.StreamingAudioSource {

    static const FORMAT = {
        :containerFormat => Audio.CONTAINER_OGG,
        :codec => Audio.CODEC_OPUS,
        :frequency => Audio.FREQ_16_KHZ,
        :channels => Audio.CHANNEL_MONO
    } as Audio.AudioFormat;

    var finishing as Boolean = false;

    // The pieces not yet taken by the player, as they came (the voice's own pieces: no copy)
    private var _waiting as Array<ByteArray> = [] as Array<ByteArray>;
    private var _index as Number = 0;          // the piece being handed over
    private var _taken as Number = 0;          // of that piece, handed to the player already
    private var _ended as Boolean = false;
    private var _onError as Method(source as VoiceSource) as Void;

    function initialize(buffer as Number, onError as Method(source as VoiceSource) as Void) {
        StreamingAudioSource.initialize({ :format => FORMAT, :bufferSize => buffer });
        _onError = onError;
    }

    function add(data as ByteArray) as Void {
        if (_index > 0) {
            _waiting = _waiting.slice(_index, null);
            _index = 0;
        }
        _waiting.add(data);
        hand(getBufferSize());
    }

    function finish() as Void {
        finishing = true;
        hand(getBufferSize());
    }

    //! Called by the system, not the app: a refusal here would reach no catch of ours - the stream's error then
    function onReadyForData(freeSpace as Number) as Void {
        try {
            hand(freeSpace);
        } catch (e) {
            _onError.invoke(self);
        }
    }

    function onError(error as Audio.Output.Error) as Void {
        _onError.invoke(self);
    }

    //! The player takes the bytes (a test makes it refuse)
    function take(buffer as ByteArray) as Number {
        return append(buffer);
    }

    //! As much as the player takes - only that much is copied, not the rest each time (a large
    //! piece is handed over in many calls while it plays); the end once everything is taken
    private function hand(room as Number) as Void {
        while (room > 0 && _index < _waiting.size()) {
            var piece = _waiting[_index];
            var left = piece.size() - _taken;
            if (left > 0) {
                var count = left < room ? left : room;
                var given = take(_taken == 0 && count == piece.size() ? piece : piece.slice(_taken, _taken + count));
                _taken += given;
                room -= given;
                if (given < count) {
                    break;  // the player took less: the rest when it asks again
                }
            }
            if (_taken >= piece.size()) {
                _index++;
                _taken = 0;
            }
        }
        if (finishing && _index >= _waiting.size() && !_ended) {
            _ended = true;
            end();
        }
    }
}
