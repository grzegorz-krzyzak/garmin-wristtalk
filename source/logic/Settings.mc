// SPDX-License-Identifier: Apache-2.0
import Toybox.Application;
import Toybox.Lang;
import Toybox.Math;
import Toybox.System;
import Toybox.WatchUi;

//! The app settings (the Connect IQ app on the phone; "text only" and the reply volume only in the menu,
//! hold UP) and the pairing
//! kept on the watch (the key, the address it belongs to).
module Settings {

    function number(key as String, fallback as Number) as Number {
        var value = Application.Properties.getValue(key);
        return value instanceof Number ? value : fallback;
    }

    //! The house address from the Connect IQ app, without a trailing slash; a dev build may bring a
    //! default for the simulator (devHouseUrl, see dev.jungle)
    function houseUrl() as String {
        var value = Application.Properties.getValue("houseUrl");
        var url = value instanceof String && value.length() > 0 ? value : devHouseUrl();
        while (url.length() > 0 && "/".equals(url.substring(url.length() - 1, url.length()))) {
            url = url.substring(0, url.length() - 1) as String;
        }
        // The setting starts as "https://", so the field shows in the Connect IQ app: no host yet = no address
        if (url.equals("https:") || url.equals("http:")) {
            return devHouseUrl();
        }
        return url;
    }

    function flag(key as String, fallback as Boolean) as Boolean {
        var value = Application.Properties.getValue(key);
        return value instanceof Boolean ? value : fallback;
    }

    function listenOnOpen() as Boolean {
        return flag("listenOnOpen", true);
    }

    function listenAfterReply() as Boolean {
        return number("afterReply", 0) == 1;
    }

    function textOnly() as Boolean {
        return !Capabilities.hasSpeaker() || number("replyMode", 0) == 1;
    }

    function setTextOnly(on as Boolean) as Void {
        Application.Properties.setValue("replyMode", on ? 1 : 0);
    }

    //! The reply's volume for the player (0-100): Quiet, Medium, Loud - Medium at 60 was too quiet on the
    //! fēnix 8; Loud stays at 95, as heard since 1.6 - a margin below the player's full, where a speaker may distort
    function volume() as Number {
        var level = volumeLevel();
        return level == 0 ? 40 : (level == 2 ? 95 : 70);
    }

    //! The level chosen in the app's menu: 0 = Quiet, 1 = Medium, 2 = Loud (also what the phone setting
    //! stored before 1.7.7 - the same property, so it carries over)
    function volumeLevel() as Number {
        var level = number("volume", 1);
        return level < 0 || level > 2 ? 1 : level;
    }

    function setVolumeLevel(level as Number) as Void {
        Application.Properties.setValue("volume", level);
    }

    //! The menu's "Vibration" switch: on unless switched off. Kept where the phone's list kept it
    //! (before 1.7.9: 0 "Full", 1 "Minimal", 2 "Off") - a stored 0 or 1 is on, so nobody loses
    //! vibration with the update; the switch writes 1 or 2
    function vibrationOn() as Boolean {
        return number("vibration", 1) != 2;
    }

    function setVibrationOn(on as Boolean) as Void {
        Application.Properties.setValue("vibration", on ? 1 : 2);
    }

    // The shortest idle time of the setting: with less, "Exit?" would be up longer than the quiet before
    // it - a shorter stored value counts as this, and dropShortIdle writes it over
    const IDLE_MIN_S = 30;

    function idleExitMs() as Number {
        var dev = devIdleExitMs();
        if (dev > 0) {
            return dev;
        }
        var s = number("idleExitS", IDLE_MIN_S);
        return (s < IDLE_MIN_S ? IDLE_MIN_S : s) * 1000;
    }

    //! A stored idle time shorter than the setting offers becomes the shortest one, so that the phone
    //! shows what the watch does
    function dropShortIdle() as Void {
        if (number("idleExitS", IDLE_MIN_S) < IDLE_MIN_S) {
            Application.Properties.setValue("idleExitS", IDLE_MIN_S);
        }
    }

    const COMPLICATION_TEXT_MAX = 12;

    //! The watch face complication's text from the settings: up to 12 characters (the setting checks
    //! it too), empty = the icon alone; not set yet = the app's name
    function complicationText() as String {
        var value = Application.Properties.getValue("complicationText");
        if (!(value instanceof String)) {
            return "WristTalk";
        }
        return value.length() > COMPLICATION_TEXT_MAX ? value.substring(0, COMPLICATION_TEXT_MAX) as String : value;
    }

    // Texts loaded once and kept: the view draws them every frame, and loading a resource each time cost
    // more than keeping it. Bounded by the app's own strings (about 80, a few kB at most)
    var _texts as Dictionary<ResourceId, String> = {} as Dictionary<ResourceId, String>;

    function text(id as ResourceId) as String {
        var text = _texts[id];
        if (text == null) {
            text = WatchUi.loadResource(id) as String;
            _texts[id] = text;
        }
        return text;
    }

    // --- pairing ---

    //! The watch's key, if paired for the current address
    function key() as String? {
        var key = Application.Storage.getValue("key");
        var pairedUrl = Application.Storage.getValue("pairedUrl");
        if (key instanceof String && pairedUrl instanceof String && pairedUrl.equals(houseUrl())) {
            return key;
        }
        return null;
    }

    function setKey(key as String) as Void {
        Application.Storage.setValue("key", key);
        Application.Storage.setValue("pairedUrl", houseUrl());
    }

    function clearKey() as Void {
        Application.Storage.deleteValue("key");
        Application.Storage.deleteValue("pairedUrl");
    }

    //! The pairing in progress ([pair id, code]): kept on the watch, so the app closed and opened
    //! again during pairing goes on with the same pairing - it collects a key confirmed meanwhile
    function pairingInProgress() as Array<String>? {
        var id = Application.Storage.getValue("pairId");
        var code = Application.Storage.getValue("pairCode");
        var url = Application.Storage.getValue("pairUrl");
        if (id instanceof String && code instanceof String && url instanceof String && url.equals(houseUrl())) {
            return [id, code] as Array<String>;
        }
        return null;
    }

    function setPairingInProgress(id as String, code as String) as Void {
        Application.Storage.setValue("pairId", id);
        Application.Storage.setValue("pairCode", code);
        Application.Storage.setValue("pairUrl", houseUrl());
    }

    function clearPairingInProgress() as Void {
        Application.Storage.deleteValue("pairId");
        Application.Storage.deleteValue("pairCode");
        Application.Storage.deleteValue("pairUrl");
    }

    //! What the integration shows when pairing: the watch's identity
    function watchInfo() as Dictionary<Object, Object> {
        var id = System.getDeviceSettings().uniqueIdentifier;
        if (id == null) {
            var stored = Application.Storage.getValue("fallbackId");
            if (stored instanceof String) {
                id = stored;
            } else {
                id = Ids.random();
                Application.Storage.setValue("fallbackId", id);
            }
        }
        return { "unique_id" => id, "model" => text(Rez.Strings.ModelName), "app" => APP_VERSION } as Dictionary<Object, Object>;
    }
}
