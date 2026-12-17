// SPDX-License-Identifier: Apache-2.0
import Toybox.Application;
import Toybox.Lang;
import Toybox.Test;
import Toybox.WatchUi;

// The watch face complication's text from the settings: the owner's text as typed, cut at 12
// characters, empty = the icon alone. The reply volume chosen in the menu.

(:test)
function theComplicationTextIsTheOwnersUpToTwelveCharacters(logger as Test.Logger) as Boolean {
    var kept = Application.Properties.getValue("complicationText");
    Application.Properties.setValue("complicationText", "HA Talk");
    var short = Settings.complicationText();
    Application.Properties.setValue("complicationText", "WristTalk Home Assistant");
    var long = Settings.complicationText();
    Application.Properties.setValue("complicationText", "");
    var empty = Settings.complicationText();
    Application.Properties.setValue("complicationText", "Mów do domu");
    var polish = Settings.complicationText();
    if (kept != null) {
        Application.Properties.setValue("complicationText", kept as Application.PropertyValueType);
    }
    Test.assertEqual(short, "HA Talk");
    Test.assertEqual(long, "WristTalk Ho");
    Test.assertEqual(empty, "");
    // Typed as is - no letters replaced
    Test.assertEqual(polish, "Mów do domu");
    return true;
}

(:test)
function theStoredVolumeLevelIsThePlayersVolume(logger as Test.Logger) as Boolean {
    var kept = Settings.volumeLevel();
    var levels = [] as Array<Number>;
    for (var level = 0; level <= 2; level++) {
        Settings.setVolumeLevel(level);
        levels.add(Settings.volumeLevel());
        levels.add(Settings.volume());
    }
    // A value no menu sets (an old or broken store): Medium
    Application.Properties.setValue("volume", 7);
    var broken = Settings.volumeLevel();
    var brokenVolume = Settings.volume();
    Settings.setVolumeLevel(kept);
    Test.assertEqual(levels.toString(), [0, 40, 1, 70, 2, 95].toString());
    Test.assertEqual(broken, 1);
    Test.assertEqual(brokenVolume, 70);
    return true;
}

(:test)
function theMenuShowsTheVolumeLevel(logger as Test.Logger) as Boolean {
    var kept = Settings.volumeLevel();
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    Settings.setVolumeLevel(2);
    var menu = AppMenu.build(c);
    var at = menu.findItemById(:volume);
    var label = at >= 0 ? menu.getItem(at).getSubLabel() : null;
    var levels = AppMenu.buildVolume();
    var names = [] as Array<String?>;
    for (var i = 0; i < 3; i++) {
        names.add(levels.getItem(i).getLabel());
        Test.assertEqual(levels.getItem(i).getId(), i);
    }
    Settings.setVolumeLevel(kept);
    ConversationTests.tearDown(c);
    Test.assert(at >= 0);
    Test.assertEqual(label, Settings.text(Rez.Strings.VolumeLoud));
    Test.assertEqual(names.toString(), [Settings.text(Rez.Strings.VolumeQuiet), Settings.text(Rez.Strings.VolumeMedium),
        Settings.text(Rez.Strings.VolumeLoud)].toString());
    return true;
}

(:test)
function theMenusVibrationSwitchFollowsTheSettingAfterTheVolume(logger as Test.Logger) as Boolean {
    var kept = Settings.vibrationOn();
    var t = ConversationTests.setUp(true);
    var c = t[0] as Conversation;
    Settings.setVibrationOn(false);
    var menu = AppMenu.build(c);
    var at = menu.findItemById(:vibration);
    var off = at >= 0 ? (menu.getItem(at) as WatchUi.ToggleMenuItem).isEnabled() : null;
    var volumeAt = menu.findItemById(:volume);
    var versionAt = menu.findItemById(:version);
    Settings.setVibrationOn(true);
    var on = (AppMenu.build(c).getItem(at) as WatchUi.ToggleMenuItem).isEnabled();
    Settings.setVibrationOn(kept);
    ConversationTests.tearDown(c);
    // Every watch WristTalk runs on vibrates: the switch is there, right after the volume, before the version
    Test.assertEqual(at, volumeAt + 1);
    Test.assert(at < versionAt);
    Test.assertEqual(off, false);
    Test.assertEqual(on, true);
    return true;
}
