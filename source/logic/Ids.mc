// SPDX-License-Identifier: Apache-2.0
import Toybox.Cryptography;
import Toybox.Lang;
import Toybox.StringUtil;

//! Random ids: the command's session and the watch's fallback id. From the system's generator - Math.rand
//! unseeded starts the same sequence at every launch
module Ids {

    const BYTES = 8;   // 16 hex characters - the integration takes 1 to 32

    function random() as String {
        var hex = StringUtil.convertEncodedString(Cryptography.randomBytes(BYTES), {
            :fromRepresentation => StringUtil.REPRESENTATION_BYTE_ARRAY,
            :toRepresentation => StringUtil.REPRESENTATION_STRING_HEX
        }) as String;
        return hex.toLower();
    }
}
