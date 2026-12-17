// SPDX-License-Identifier: Apache-2.0
import Toybox.Lang;
import Toybox.WatchUi;

//! The app's menu (hold UP): "Text only" where the watch has a speaker, the reply volume, "Vibration"
//! where the watch vibrates, "Pair again" when paired, and the app's version (to read only)
module AppMenu {

    //! "Pair again?" put up over the menu last - the view tells it from the watch's own questions
    var pairQuestion as WatchUi.Confirmation? = null;

    function build(conversation as Conversation) as WatchUi.Menu2 {
        var menu = new WatchUi.Menu2({ :title => Settings.text(Rez.Strings.AppName) });
        if (Capabilities.hasSpeaker()) {
            menu.addItem(new WatchUi.ToggleMenuItem(Settings.text(Rez.Strings.ModeTextOnly), null,
                :textOnly, Settings.textOnly(), {}));
        }
        menu.addItem(new WatchUi.MenuItem(Settings.text(Rez.Strings.VolumeTitle), volumeName(Settings.volumeLevel()),
            :volume, {}));
        if (Capabilities.hasVibration()) {
            menu.addItem(new WatchUi.ToggleMenuItem(Settings.text(Rez.Strings.VibrationTitle), null,
                :vibration, Settings.vibrationOn(), {}));
        }
        if (conversation.canPairAgain()) {
            menu.addItem(new WatchUi.MenuItem(Settings.text(Rez.Strings.PairAgain), null, :pairAgain, {}));
        }
        menu.addItem(new WatchUi.MenuItem(Settings.text(Rez.Strings.Version), APP_VERSION, :version, {}));
        return menu;
    }

    function volumeName(level as Number) as String {
        return Settings.text(level == 0 ? Rez.Strings.VolumeQuiet : (level == 2 ? Rez.Strings.VolumeLoud
            : Rez.Strings.VolumeMedium));
    }

    //! The levels, as Garmin's own list settings: no title, no mark - the cursor stands on the current one
    function buildVolume() as WatchUi.Menu2 {
        var menu = new WatchUi.Menu2({});
        for (var level = 0; level <= 2; level++) {
            menu.addItem(new WatchUi.MenuItem(volumeName(level), null, level, {}));
        }
        menu.setFocus(Settings.volumeLevel());
        return menu;
    }
}

class AppMenuDelegate extends WatchUi.Menu2InputDelegate {

    private var _conversation as Conversation;

    function initialize(conversation as Conversation) {
        Menu2InputDelegate.initialize();
        _conversation = conversation;
    }

    function onSelect(item as WatchUi.MenuItem) as Void {
        _conversation.onMenuUsed();
        if (item.getId() == :textOnly) {
            // The switch flips in place and the menu stays, as in Garmin's own menus; BACK closes it
            _conversation.setTextOnly((item as WatchUi.ToggleMenuItem).isEnabled());
        } else if (item.getId() == :vibration) {
            // Flips in place as "Text only"; the next cue follows it
            Settings.setVibrationOn((item as WatchUi.ToggleMenuItem).isEnabled());
        } else if (item.getId() == :volume) {
            WatchUi.pushView(AppMenu.buildVolume(), new VolumeMenuDelegate(_conversation, item), WatchUi.SLIDE_LEFT);
        } else if (item.getId() == :pairAgain) {
            // The question over the menu: NO comes back to the menu, as in Garmin's own menus
            var question = new WatchUi.Confirmation(Settings.text(Rez.Strings.PairAgainQuestion));
            AppMenu.pairQuestion = null;
            WatchUi.pushView(question, new PairAgainDelegate(_conversation), WatchUi.SLIDE_IMMEDIATE);
            AppMenu.pairQuestion = question;
        }
    }

    //! Paging past the menu's end is an action too (its limit starts again); the menu does what it does
    function onNextPage() as Boolean {
        _conversation.onMenuUsed();
        return false;
    }

    function onPreviousPage() as Boolean {
        _conversation.onMenuUsed();
        return false;
    }
}

//! A level chosen: kept (the next reply plays at it), the menu's item shows it, back to the menu; BACK: back
//! with no change (the default)
class VolumeMenuDelegate extends WatchUi.Menu2InputDelegate {

    private var _conversation as Conversation;
    private var _item as WatchUi.MenuItem;

    function initialize(conversation as Conversation, item as WatchUi.MenuItem) {
        Menu2InputDelegate.initialize();
        _conversation = conversation;
        _item = item;
    }

    function onSelect(item as WatchUi.MenuItem) as Void {
        _conversation.onMenuUsed();
        var level = item.getId() as Number;
        Settings.setVolumeLevel(level);
        _item.setSubLabel(AppMenu.volumeName(level));
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
    }

    function onBack() as Void {
        _conversation.onMenuUsed();
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
    }

    function onNextPage() as Boolean {
        _conversation.onMenuUsed();
        return false;
    }

    function onPreviousPage() as Boolean {
        _conversation.onMenuUsed();
        return false;
    }
}

class PairAgainDelegate extends WatchUi.ConfirmationDelegate {

    private var _conversation as Conversation;

    function initialize(conversation as Conversation) {
        ConfirmationDelegate.initialize();
        _conversation = conversation;
    }

    //! YES: the pairing starts and the menu goes too - the question closes itself after this, so
    //! the pop here takes the menu under it and the code shows at once. NO: back to the menu
    function onResponse(response as WatchUi.Confirm) as Boolean {
        if (response == WatchUi.CONFIRM_YES) {
            _conversation.pairAgain();
            WatchUi.popView(WatchUi.SLIDE_IMMEDIATE);
        } else {
            _conversation.onMenuUsed();  // back to the menu: its limit starts again
        }
        return true;
    }
}
