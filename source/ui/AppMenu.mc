// SPDX-License-Identifier: Apache-2.0
import Toybox.Lang;
import Toybox.WatchUi;

//! The app's menu (hold UP): "Text only" where the watch has a speaker, "Pair again" when paired,
//! and the app's version (to read only)
module AppMenu {

    //! "Pair again?" put up over the menu last - the view tells it from the watch's own questions
    var pairQuestion as WatchUi.Confirmation? = null;

    function build(conversation as Conversation) as WatchUi.Menu2 {
        var menu = new WatchUi.Menu2({ :title => Settings.text(Rez.Strings.AppName) });
        if (Capabilities.hasSpeaker()) {
            menu.addItem(new WatchUi.ToggleMenuItem(Settings.text(Rez.Strings.ModeTextOnly), null,
                :textOnly, Settings.textOnly(), {}));
        }
        if (conversation.canPairAgain()) {
            menu.addItem(new WatchUi.MenuItem(Settings.text(Rez.Strings.PairAgain), null, :pairAgain, {}));
        }
        menu.addItem(new WatchUi.MenuItem(Settings.text(Rez.Strings.Version), Settings.APP_VERSION, :version, {}));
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
