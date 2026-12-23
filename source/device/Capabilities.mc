// SPDX-License-Identifier: Apache-2.0
import Toybox.Attention;
import Toybox.Audio;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.WatchUi;
import Toybox.System;

//! What this watch can do - the only place that checks the model or `has`. The logic and the UI
//! ask here.
module Capabilities {

    function hasSpeaker() as Boolean {
        return Toybox has :Audio && Audio has :Output;
    }

    function hasVibration() as Boolean {
        return Attention has :vibrate;
    }

    //! Touch can be switched off on the watch, so this is asked while running
    function hasTouch() as Boolean {
        return System.getDeviceSettings().isTouchScreen;
    }

    //! The screen: its size in pixels and its shape - a round screen (the fēnix family) or a rectangle
    //! (the Venu X1); the UI's `Layout` works out where everything goes from these
    function screenWidth() as Number {
        return System.getDeviceSettings().screenWidth;
    }

    function screenHeight() as Number {
        return System.getDeviceSettings().screenHeight;
    }

    function hasRoundScreen() as Boolean {
        return System.getDeviceSettings().screenShape == System.SCREEN_SHAPE_ROUND;
    }

    //! Smooth edges for the arcs and round shapes where the watch can draw them (Connect IQ 3.2+);
    //! without it the MIP screen shows every stair step
    function smoothEdges(dc as Graphics.Dc) as Void {
        if (dc has :setAntiAlias) {
            dc.setAntiAlias(true);
        }
    }

    //! Watch faces can show WristTalk as a complication (Connect IQ 4.2)
    function canPublishComplication() as Boolean {
        return Toybox has :Complications;
    }

    //! The watch's action menu (Venu 4, vívoactive 6, Venu X1 ... - API 5.1.1): a bar at the right edge,
    //! swiped left; these watches never send onMenu (no hold UP), so the app's menu opens from it
    function hasActionMenu() as Boolean {
        return WatchUi.View has :setActionMenuIndicator;
    }

    function hasNoiseFilter() as Boolean {
        return Audio.Capture.getSupportedFilters().indexOf(Audio.Capture.FILTER_NREC) >= 0;
    }
}
