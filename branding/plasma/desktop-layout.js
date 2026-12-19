loadTemplate("org.kde.plasma.desktop.defaultPanel")

// The default launchers include Discover, which HixOS does not install
var allPanels = panels();
for (var p = 0; p < allPanels.length; p++) {
    var tasks = allPanels[p].widgets("org.kde.plasma.icontasks");
    for (var t = 0; t < tasks.length; t++) {
        tasks[t].currentConfigGroup = ["General"];
        tasks[t].writeConfig("launchers", [
            "applications:systemsettings.desktop",
            "applications:com.mitchellh.ghostty.desktop",
            "preferred://filemanager",
            "preferred://browser"
        ]);
    }
}

var allDesktops = desktopsForActivity(currentActivity());
for (var i = 0; i < allDesktops.length; i++) {
    allDesktops[i].wallpaperPlugin = "org.kde.image";
}
