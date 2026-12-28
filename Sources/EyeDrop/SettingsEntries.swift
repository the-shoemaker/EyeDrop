import SwiftUI

/// Everything the search in the settings can lead to. A new setting needs a line here and `.partSpot` with the same name on its row.
/// `--snapshot-settings` opens every one of them and reports what doesn't arrive. Other words are in English and German, each a phrase of its own.
@MainActor
enum SettingsEntries {
    static var all: [PartEntry] { general + loupe + color + copying + history + about }

    /// Found by its title in both languages too, whichever one the system speaks.
    private static func entry(_ title: LocalizedStringResource, page: String, section: LocalizedStringResource? = nil, also: String, spot: String? = nil,
                              needs: (title: LocalizedStringResource, spot: String)? = nil) -> PartEntry {
        let titles = title.key + ", " + (german?.localizedString(forKey: title.key, value: title.key, table: nil) ?? "")
        return PartEntry(title, page: page, section: section, also: also + ", " + titles, spot: spot, needs: needs)
    }
    private static let german = Bundle.main.path(forResource: "de", ofType: "lproj").flatMap(Bundle.init(path:))

    private static var general: [PartEntry] {
        let picking: [PartEntry] = PickingKey.all.map {
            entry($0.title, page: "general", section: "While picking", also: "keyboard, mouse, Tastatur, Maus, beim Aufnehmen, " + $0.also, spot: $0.id)
        }
        return [
            entry("General", page: "general", also: "shortcuts, hotkeys, startup, keys, Kurzbefehle, Tastenkürzel, Start"),
            entry("Pick color", page: "general", section: "Shortcut", also: "shortcut, hotkey, start picking, eyedropper, Kurzbefehl, Tastenkürzel, Pipette", spot: "pick"),
            entry("Show history", page: "general", section: "Shortcut", also: "shortcut, hotkey, floating window, recent colors, open history, Kurzbefehl, Tastenkürzel, Fenster, letzte Farben", spot: "showHistory"),
            entry("Compare with last pick", page: "general", section: "Shortcut", also: "shortcut, hotkey, difference, delta e, Kurzbefehl, Unterschied", spot: "compare"),
            entry("Pick text and background", page: "general", section: "Shortcut", also: "shortcut, hotkey, contrast, Kurzbefehl, Kontrast", spot: "pickBoth"),
            entry("Pick a color now", page: "general", section: "Shortcut", also: "try, ausprobieren, testen", spot: "pickNow"),
            entry("Open at Login", page: "general", section: "Startup", also: "start automatically, autostart, launch at startup, boot, automatisch starten, Anmeldung, hochfahren", spot: "login"),
            entry("Show in menu bar", page: "general", section: "Startup", also: "menu bar icon, hide icon, status item, dock, Menüleiste, Symbol ausblenden", spot: "menuBar"),
            entry("Show Welcome Again", page: "general", section: "Startup", also: "introduction, tour, start, help, Einführung, Willkommen, Hilfe", spot: "welcome"),
        ] + picking
    }

    private static var loupe: [PartEntry] {
        [
            entry("Loupe", page: "loupe", also: "magnifier, magnifying glass, lens, preview, Vergrösserungsglas, Vorschau"),
            entry("Shape", page: "loupe", section: "Preview", also: "circle, squircle, round, square, Kreis, rund, eckig, Quadrat", spot: "shape"),
            entry("Size", page: "loupe", section: "Look", also: "bigger, smaller, large, diameter, grösser, kleiner, Durchmesser", spot: "size"),
            entry("Starting zoom", page: "loupe", section: "Look", also: "magnification, default zoom, level, Vergrösserung, Zoomstufe", spot: "startZoom"),
            entry("Remember last zoom", page: "loupe", section: "Look", also: "keep zoom, Zoom behalten", spot: "rememberZoom"),
            entry("Show pixel grid", page: "loupe", section: "Look", also: "lines, Linien, Raster", spot: "grid"),
            entry("Show color value below loupe", page: "loupe", section: "Look", also: "label, hex, code, Beschriftung", spot: "label"),
            entry("Include the color's name", page: "loupe", section: "Look", also: "color names, label, Farbnamen", spot: "name"),
            entry("Sample", page: "loupe", section: "Look", also: "average, sample size, 3 by 3, 5 by 5, Durchschnitt, Mittelwert, Pixel", spot: "sample"),
            entry("Scroll to zoom", page: "loupe", section: "Zoom", also: "mouse wheel, trackpad, modifier, Mausrad, scrollen", spot: "scrollZoom"),
            entry("Zoom speed", page: "loupe", section: "Zoom", also: "faster, slower, sensitivity, schneller, langsamer, Empfindlichkeit", spot: "zoomSpeed"),
            entry("Smooth zoom", page: "loupe", section: "Zoom", also: "animation, glide, gleiten, weich", spot: "smoothZoom"),
            entry("Invert scroll direction", page: "loupe", section: "Zoom", also: "reverse, natural scrolling, umkehren, umgekehrt, natürliches Scrollen", spot: "invertScroll"),
            entry("Precision speed", page: "loupe", section: "Precision", also: "slow, shift, fine control, accurate, langsam, fein, genau", spot: "precision"),
            entry("Haptic ticks", page: "loupe", section: "Precision", also: "vibration, trackpad feedback, force touch, Haptik, vibrieren", spot: "haptic"),
            entry("Loupe settings", page: "loupe", also: "restore defaults, reset loupe, default settings, factory, zurücksetzen, Standard wiederherstellen", spot: "resetLoupe"),
        ]
    }

    private static var color: [PartEntry] {
        [
            entry("Color", page: "color", also: "color profile, accuracy, Farbprofil, Genauigkeit"),
            entry("Color space", page: "color", section: "Output", also: "srgb, display p3, adobe rgb, profile, gamut, output, Profil, Farbumfang", spot: "colorSpace"),
            entry("Warn when a color is out of gamut", page: "color", section: "Output", also: "warning, clipped, wide gamut, p3, Warnung, abgeschnitten", spot: "gamut"),
            entry("Recommended settings", page: "color", section: "Output", also: "reset color, defaults, Farbe zurücksetzen, Standard", spot: "resetColor"),
            entry("Displays", page: "color", also: "monitor, screen, icc profile, Bildschirm, Anzeige", spot: "displays"),
        ]
    }

    private static var copying: [PartEntry] {
        // The key only shows once it's needed. Until then the search leads to the setting that brings it up.
        let hasKey = Settings.shared.pasteMode == .modifier
        return [
            entry("Copying", page: "copy", also: "copy, clipboard, formats, Zwischenablage, Formate"),
            entry("Click", page: "copy", section: "Formats", also: "default format, hex, rgb, hsl, oklch, swiftui, css, format, Standardformat", spot: "click"),
            entry("Option-click", page: "copy", section: "Formats", also: "modifier, alt, second format, Wahltaste, zweites Format", spot: "optionClick"),
            entry("Command-click", page: "copy", section: "Formats", also: "modifier, cmd, second format, Befehlstaste, zweites Format", spot: "commandClick"),
            entry("Control-click", page: "copy", section: "Formats", also: "modifier, ctrl, second format, Steuerungstaste, zweites Format", spot: "controlClick"),
            entry("Lowercase hex", page: "copy", section: "Formats", also: "uppercase, capital letters, small letters, Grossbuchstaben, Kleinbuchstaben", spot: "lowercase"),
            entry("Your formats", page: "copy", also: "custom format, template, placeholder, own format, add format, add example, eigenes Format, Vorlage, Platzhalter, Format hinzufügen", spot: "ownFormats"),
            entry("Paste into the app you're in", page: "copy", section: "Paste", also: "paste automatically, insert, auto paste, automatisch einfügen", spot: "paste"),
            entry("Key", page: "copy", section: "Paste", also: "paste key, paste modifier, Taste zum Einfügen", spot: "pasteKey", needs: hasKey ? nil : (title: "While holding a key", spot: "paste")),
            entry("Keep picking", page: "copy", section: "After copying", also: "stay open, several colors, multiple, offen lassen, mehrere Farben", spot: "keepPicking"),
            entry("Show copied pill", page: "copy", section: "After copying", also: "notification, confirmation, message, Bestätigung, Meldung, Hinweis", spot: "pill"),
            entry("Show for", page: "copy", section: "After copying", also: "pill duration, how long, seconds, Dauer, wie lange, Sekunden", spot: "pillDuration"),
            entry("Play sound", page: "copy", section: "After copying", also: "mute, silent, audio, drop, stumm, leise, Ton aus", spot: "playSound"),
            entry("Sound", page: "copy", section: "After copying", also: "audio, drop, which sound, Klang, Tropfen", spot: "sound"),
        ]
    }

    private static var history: [PartEntry] {
        [
            entry("History", page: "history", also: "recent colors, saved colors, pinned, letzte Farben, gespeicherte Farben, angeheftet"),
            entry("Colors", page: "history", also: "recent, pinned, clear history, delete colors, erase, Verlauf löschen, Farben löschen, angeheftet", spot: "colors"),
            entry("All Colors", page: "history/all", also: "show all, whole history, alle anzeigen, ganzer Verlauf"),
            entry("Save picked colors", page: "history", section: "Options", also: "turn off history, privacy, remember, Verlauf ausschalten, merken", spot: "saveHistory"),
            entry("Keep colors for", page: "history", section: "Options", also: "30 days, clear automatically, delete old colors, forever, history limit, 30 Tage, automatisch löschen, für immer, Limit", spot: "keepFor"),
            entry("Contrast", page: "contrast", also: "wcag, apca, readability, accessibility, contrast checker, Lesbarkeit, Barrierefreiheit"),
            entry("Permissions", page: "permissions", also: "access, privacy, allow, Rechte, Zugriff, erlauben"),
            entry("Screen Recording", page: "permissions", also: "screen capture, permission, black, privacy, Bildschirm aufnehmen, schwarz, Rechte", spot: "permission screen-recording"),
            entry("Accessibility", page: "permissions", also: "paste permission, privacy, Rechte, Einfügen erlauben", spot: "permission accessibility"),
            entry("Restart EyeDrop", page: "permissions", also: "relaunch, check again, neu starten, erneut prüfen", spot: "restart"),
        ]
    }

    /// The titles are the library's own words.
    private static var about: [PartEntry] {
        func entry(_ english: String, _ german: String, page: String = "about", _ also: String, spot: String? = nil) -> PartEntry {
            PartEntry(.ready(partSay(english, german)), page: page, also: "\(also), \(english), \(german)", spot: spot)
        }
        return [
            entry("About", "Über", "version, info, Information"),
            entry("Quit EyeDrop", "EyeDrop beenden", "exit, close, stop, schliessen, ausschalten", spot: "quit"),
            entry("Updates", "Updates", "check now, new version, upgrade, sparkle, jetzt suchen, neue Version, aktualisieren", spot: "updates"),
            entry("Check Automatically", "Automatisch suchen", "automatic updates, automatische Updates", spot: "updates.automatic"),
            entry("Download and Install Automatically", "Automatisch laden und installieren", "automatic updates, automatische Updates", spot: "updates.installs"),
            entry("Privacy", "Datenschutz", page: "about/privacy", "data, tracking, analytics, Daten"),
            entry("Acknowledgements", "Mitwirkende und Lizenzen", page: "about/credits", "licenses, licences, open source, sparkle"),
            entry("Help and Feedback", "Hilfe und Feedback", "support, bug, problem, contact, issue, Fehler, Kontakt", spot: "support"),
            entry("Website", "Website", "homepage, web page, nsbmedia, Webseite, Homepage", spot: "website"),
            entry("Source Code", "Quellcode", "github, repository", spot: "source"),
            entry("What’s New", "Was ist neu", "release notes, changelog, version history, Neuigkeiten, Versionen, Änderungen", spot: "news"),
        ]
    }
}
