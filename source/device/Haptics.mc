// SPDX-License-Identifier: Apache-2.0
import Toybox.Attention;
import Toybox.Lang;

enum Buzz {
    BUZZ_REPLY,
    BUZZ_WARNING,
    BUZZ_ERROR
}

//! Vibration cues: one short when the reply is ready (the wrist can go down) and before closing on idle,
//! one long on an error. Whether the "Vibration" switch allows them the conversation decides; this only
//! vibrates.
module Haptics {

    function vibrate(kind as Buzz) as Void {
        if (!Capabilities.hasVibration()) {
            return;
        }
        var pattern = [];
        if (kind == BUZZ_REPLY || kind == BUZZ_WARNING) {
            pattern = [new Attention.VibeProfile(50, 120)];
        } else {
            pattern = [new Attention.VibeProfile(80, 400)];
        }
        Attention.vibrate(pattern);
    }
}
