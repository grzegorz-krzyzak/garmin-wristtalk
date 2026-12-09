// SPDX-License-Identifier: Apache-2.0
import Toybox.Lang;

//! Plain words for a request that failed (the code only in the text where it helps support)
module Messages {

    function describe(result as Result) as String {
        switch (result.kind) {
            case RESULT_NO_PHONE: return Settings.text(Rez.Strings.ErrNoPhone);
            case RESULT_TIMEOUT: return Settings.text(Rez.Strings.ErrTimeout);
            case RESULT_TOO_LARGE: return Settings.text(Rez.Strings.ErrTooLong);
            case RESULT_TOO_MANY: return Settings.text(Rez.Strings.ErrTooMany);
            case RESULT_BUSY: return Settings.text(Rez.Strings.ErrBusy);
            case RESULT_STT_FAILED: return Settings.text(Rez.Strings.ErrSttFailed);
            case RESULT_UPDATE_APP: return Settings.text(Rez.Strings.ErrUpdateApp);
            case RESULT_UPDATE_INTEGRATION: return Settings.text(Rez.Strings.ErrUpdateIntegration);
            case RESULT_HTTPS: return Settings.text(Rez.Strings.ErrHttps);
            case RESULT_NO_ADDRESS: return Settings.text(Rez.Strings.PairNoAddress);
            case RESULT_NOT_READY: return Settings.text(Rez.Strings.ErrNotReady);
            case RESULT_SERVER:
                // The status: Connect IQ drops the body (and the integration's error code) of a 5xx
                return Lang.format(Settings.text(Rez.Strings.ErrRejected), [result.code]);
        }
        return Lang.format(Settings.text(Rez.Strings.ErrConnection), [result.code]);
    }

    //! Whether START helps; not when something is to be done elsewhere (an update, the address) -
    //! the message says what. Speech-to-text failing is worth another try: the integration sends it
    //! at the third failure in a row (a short sound before the speech), the next command may pass
    function retryHelps(result as Result) as Boolean {
        return result.kind != RESULT_UPDATE_APP && result.kind != RESULT_UPDATE_INTEGRATION
            && result.kind != RESULT_HTTPS && result.kind != RESULT_NO_ADDRESS;
    }
}
