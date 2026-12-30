// Sizes are in units of the font, so they fit every screen and scale
function units(count) {
    return Math.round(gridUnit * count);
}

// --- Bar on top ---
// No menu of the active window here: a long one pushes the island and the clock
// out of their places
var bar = new Panel;
bar.location = "top";
bar.height = 2 * Math.ceil(units(1.7) / 2);
bar.floating = false;
bar.opacity = "translucent";

var menu = bar.addWidget("org.kde.plasma.kickoff");
menu.currentConfigGroup = ["General"];
menu.writeConfig("icon", "hixos-menu");
menu.writeConfig("menuLabel", "HixOS");
// Between two spacers a widget stands in the middle of the screen
bar.addWidget("org.kde.plasma.panelspacer");
var island = bar.addWidget("org.hixos.island"); // also makes the bar see-through
island.globalShortcut = "Meta+H";
bar.addWidget("org.kde.plasma.panelspacer");
bar.addWidget("org.kde.plasma.systemtray");
var controls = bar.addWidget("org.hixos.controls");
controls.globalShortcut = "Meta+Shift+H";
var clock = bar.addWidget("org.kde.plasma.digitalclock");
clock.currentConfigGroup = ["Appearance"];
clock.writeConfig("dateDisplayFormat", 1); // beside the time
clock.writeConfig("dateFormat", "custom");
clock.writeConfig("customDateFormat", "ddd d MMM");

// --- Dock ---
var dock = new Panel;
dock.location = "bottom";
dock.alignment = "center";
dock.lengthMode = "fit";
dock.height = 2 * Math.ceil(units(3.2) / 2);
dock.floating = true;
dock.hiding = "dodgewindows";
dock.opacity = "translucent";

var tasks = dock.addWidget("org.kde.plasma.icontasks");
tasks.currentConfigGroup = ["General"];
tasks.writeConfig("launchers", [
    "preferred://filemanager",
    "preferred://browser",
    "applications:com.mitchellh.ghostty.desktop",
    "applications:systemsettings.desktop"
]);
dock.addWidget("org.kde.plasma.trash");

// --- Desktop ---
var video = "luisbocanegra.smart.video.wallpaper.reborn";
var allDesktops = desktopsForActivity(currentActivity());
for (var i = 0; i < allDesktops.length; i++) {
    allDesktops[i].wallpaperPlugin = video;
    allDesktops[i].currentConfigGroup = ["Wallpaper", video, "General"];
    allDesktops[i].writeConfig("VideoUrls", JSON.stringify([{
        filename: "file:///usr/share/hixos/dock/wallpaper.mp4",
        enabled: true,
        loop: true
    }]));
    allDesktops[i].writeConfig("BackgroundColor", "#1a1b26");
    // The rest are the defaults of the plugin: no sound, a pause under a
    // maximized or fullscreen window and on a low battery
    // Icons in columns from the right, the widgets are on the left
    allDesktops[i].currentConfigGroup = ["General"];
    allDesktops[i].writeConfig("arrangement", 1);
    allDesktops[i].writeConfig("alignment", 1);
}

// Widgets in a column on the left, only on the first screen
var column = [
    ["org.kde.plasma.digitalclock", 5],
    ["org.hixos.monitor", 5]
];
var y = 3;
for (var w = 0; w < column.length && allDesktops.length > 0; w++) {
    var widget = allDesktops[0].addWidget(column[w][0], units(1), units(y), units(13), units(column[w][1]));
    if (column[w][0] === "org.kde.plasma.digitalclock") {
        widget.currentConfigGroup = ["Appearance"];
        widget.writeConfig("dateDisplayFormat", 2); // below the time
        widget.writeConfig("dateFormat", "longDate");
    }
    y += column[w][1] + 0.5;
}
