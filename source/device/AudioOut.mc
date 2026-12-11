// SPDX-License-Identifier: Apache-2.0
import Toybox.Audio;
import Toybox.Lang;

//! The watch's audio output - the calls the player makes, in one object: the unit tests put a fake in its
//! place that refuses any of them, so the player's guards are tested off the watch too
class AudioOut {

    function initialize() {
    }

    function onState(callback as Null or Method(state as Audio.Output.PlaybackState) as Void) as Void {
        Audio.Output.registerStateChangeHandler(callback);
    }

    function setVolume(volume as Number) as Void {
        Audio.Output.setVolume(volume);
    }

    function play(audio as Audio.Output.AudioSource) as Void {
        Audio.Output.play(audio, 0);
    }

    function stop() as Void {
        Audio.Output.stop();
    }

    function pause() as Void {
        Audio.Output.pause();
    }

    function resume() as Void {
        Audio.Output.resume();
    }

    function position() as Number {
        return Audio.Output.getPosition();
    }
}
