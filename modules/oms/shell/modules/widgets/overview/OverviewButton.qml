import QtQuick
import qs.modules.globals
import qs.modules.services
import qs.config
import qs.modules.components
import qs.modules.theme

ToggleButton {
    buttonIcon: Icons.overview
    tooltipText: I18n.t("bar.tooltip.overview")

    onToggle: function () {
        if (OmctlService.nativeOverviewSupported) {
            OmctlService.dispatch("overview toggle");
            return;
        }
        if (GlobalStates.overviewOpen) {
            Visibilities.setActiveModule("");
        } else {
            Visibilities.setActiveModule("overview");
        }
    }
}
