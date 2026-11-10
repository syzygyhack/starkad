// Report the active window to the Starkad focus bridge.
// The bridge owns com.starkad.FocusSink and Starkad consumes FocusChanged.
(function () {
    "use strict";

    function reportActiveWindow() {
        if (typeof workspace === "undefined" || !workspace.activeWindow) {
            return;
        }
        var win = workspace.activeWindow;
        var cls = "";
        var instance = "";
        try {
            cls = String(win.resourceClass || "");
            instance = String(win.resourceName || "");
        } catch (e) {
            return;
        }
        try {
            callDBus(
                "com.starkad.FocusSink",
                "/com/starkad/FocusSink",
                "com.starkad.FocusSink",
                "SetFocusEx",
                cls,
                cls,
                instance
            );
        } catch (e) {
            // The bridge may not be running; retry on the next activation.
        }
    }

    if (typeof workspace !== "undefined" && workspace.windowActivated) {
        workspace.windowActivated.connect(reportActiveWindow);
    }
    reportActiveWindow();
})();
