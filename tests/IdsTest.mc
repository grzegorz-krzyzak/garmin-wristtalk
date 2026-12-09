// SPDX-License-Identifier: Apache-2.0
import Toybox.Lang;
import Toybox.Test;

// The command's session and the watch's fallback id: random from the system's generator, not from a
// sequence that starts the same at every launch; in the form the integration takes (1-32 lowercase hex)

(:test)
function anIdIsSixteenLowercaseHexAndNeverTheSame(logger as Test.Logger) as Boolean {
    var seen = {} as Dictionary<String, Boolean>;
    for (var i = 0; i < 100; i++) {
        var id = Ids.random();
        Test.assertEqual(id.length(), 16);
        var chars = id.toCharArray();
        for (var k = 0; k < chars.size(); k++) {
            var ch = chars[k];
            Test.assert((ch >= '0' && ch <= '9') || (ch >= 'a' && ch <= 'f'));
        }
        Test.assert(!seen.hasKey(id));
        seen[id] = true;
    }
    return true;
}
