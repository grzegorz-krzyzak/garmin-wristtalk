// SPDX-License-Identifier: Apache-2.0
import Toybox.Application;
import Toybox.Lang;
import Toybox.Test;

// What the first public release (1.6.0) kept on the watch is read the same by every later version:
// the key and the address it belongs to, a pairing in progress, the settings from the phone. A new
// version that reads them differently makes the owner pair again or lose a setting - this is where
// that shows. The values are synthetic; each test starts from an empty storage and puts back what
// was there.

const STORED_URL = "https://home.example.org";
const STORED_KEYS = ["key", "pairedUrl", "pairId", "pairCode", "pairUrl"];
const STORED_PROPERTIES = ["houseUrl", "listenOnOpen", "afterReply", "replyMode", "volume", "vibration", "idleExitS"];

function keepStored() as Dictionary<String, Object?> {
    var kept = {} as Dictionary<String, Object?>;
    for (var i = 0; i < STORED_KEYS.size(); i++) {
        kept["s:" + STORED_KEYS[i]] = Application.Storage.getValue(STORED_KEYS[i]);
    }
    for (var i = 0; i < STORED_PROPERTIES.size(); i++) {
        kept["p:" + STORED_PROPERTIES[i]] = Application.Properties.getValue(STORED_PROPERTIES[i]);
    }
    // Nothing left by other tests: only what 1.6.0 stored is read
    Application.Storage.clearValues();
    return kept;
}

function putBack(kept as Dictionary<String, Object?>) as Void {
    for (var i = 0; i < STORED_KEYS.size(); i++) {
        var value = kept["s:" + STORED_KEYS[i]];
        if (value == null) {
            Application.Storage.deleteValue(STORED_KEYS[i]);
        } else {
            Application.Storage.setValue(STORED_KEYS[i], value as Application.PropertyValueType);
        }
    }
    for (var i = 0; i < STORED_PROPERTIES.size(); i++) {
        var value = kept["p:" + STORED_PROPERTIES[i]];
        if (value != null) {
            Application.Properties.setValue(STORED_PROPERTIES[i], value as Application.PropertyValueType);
        }
    }
}

(:test)
function theStoredKeyStillBelongsToItsAddress(logger as Test.Logger) as Boolean {
    var kept = keepStored();
    // 1.6.0 stores the key under "key" and the address it was paired for, without the trailing
    // slash, under "pairedUrl"; the owner's setting may still end with one
    Application.Properties.setValue("houseUrl", STORED_URL + "/");
    Application.Storage.setValue("key", "stored-key-of-the-watch");
    Application.Storage.setValue("pairedUrl", STORED_URL);
    var key = Settings.key();
    // Another address in the settings: the key is not sent there
    Application.Properties.setValue("houseUrl", "https://other.example.org");
    var elsewhere = Settings.key();
    putBack(kept);
    Test.assertEqual(key, "stored-key-of-the-watch");
    Test.assert(elsewhere == null);
    return true;
}

(:test)
function aStoredPairingInProgressGoesOn(logger as Test.Logger) as Boolean {
    var kept = keepStored();
    Application.Properties.setValue("houseUrl", STORED_URL);
    Application.Storage.setValue("pairId", "stored-pair-id");
    Application.Storage.setValue("pairCode", "123456");
    Application.Storage.setValue("pairUrl", STORED_URL);
    var pairing = Settings.pairingInProgress();
    putBack(kept);
    Test.assert(pairing != null);
    Test.assertEqual((pairing as Array<String>)[0], "stored-pair-id");
    Test.assertEqual((pairing as Array<String>)[1], "123456");
    return true;
}

(:test)
function theStoredSettingsKeepTheirMeaning(logger as Test.Logger) as Boolean {
    var kept = keepStored();
    // The values a 1.6.0 owner may have set in the Connect IQ app, each away from its default
    Application.Properties.setValue("listenOnOpen", false);
    Application.Properties.setValue("afterReply", 1);
    Application.Properties.setValue("volume", 2);
    Application.Properties.setValue("vibration", 0);
    Application.Properties.setValue("idleExitS", 60);
    var listenOnOpen = Settings.listenOnOpen();
    var listenAfterReply = Settings.listenAfterReply();
    var volume = Settings.volume();
    var vibration = Settings.vibrationOn();
    var idleExitS = Settings.number("idleExitS", 30);
    Application.Properties.setValue("volume", 0);
    var quiet = Settings.volume();
    Application.Properties.setValue("volume", 1);
    var medium = Settings.volume();
    putBack(kept);
    Test.assertEqual(listenOnOpen, false);
    Test.assertEqual(listenAfterReply, true);
    Test.assertEqual(volume, 95);
    Test.assertEqual(quiet, 40);
    Test.assertEqual(medium, 70);
    Test.assertEqual(vibration, true);
    Test.assertEqual(idleExitS, 60);
    return true;
}

(:test)
function aStoredTextOnlyChoiceStays(logger as Test.Logger) as Boolean {
    var kept = keepStored();
    // "Text only" from the watch menu is stored as replyMode 1
    Application.Properties.setValue("replyMode", 1);
    var textOnly = Settings.textOnly();
    putBack(kept);
    Test.assertEqual(textOnly, true);
    return true;
}

(:test)
function aStoredVibrationStaysOnOrOff(logger as Test.Logger) as Boolean {
    var kept = keepStored();
    // The phone's list before 1.7.9: 0 "Full" and 1 "Minimal" are on now - nobody loses vibration with the
    // update - and 2 "Off" stays off; the menu's switch writes 1 or 2
    Application.Properties.setValue("vibration", 0);
    var full = Settings.vibrationOn();
    Application.Properties.setValue("vibration", 1);
    var minimal = Settings.vibrationOn();
    Application.Properties.setValue("vibration", 2);
    var off = Settings.vibrationOn();
    Settings.setVibrationOn(true);
    var switchedOn = Application.Properties.getValue("vibration");
    Settings.setVibrationOn(false);
    var switchedOff = Application.Properties.getValue("vibration");
    putBack(kept);
    Test.assertEqual(full, true);
    Test.assertEqual(minimal, true);
    Test.assertEqual(off, false);
    Test.assertEqual(switchedOn, 1);
    Test.assertEqual(switchedOff, 2);
    return true;
}
