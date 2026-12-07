// Nightwish Servermanager – Sprachumschaltung Deutsch/Englisch.
// Die Oberflaeche ist auf Deutsch geschrieben. Bei Englisch werden Texte im DOM uebersetzt:
// erst ganze Texte (EXAKT), dann bekannte Satzteile (TEILE), dann Muster (MUSTER).
// Logs, Konsolen, Editoren und Eingabefelder werden nie angefasst.
(function () {
  const EXAKT = {
    "Abbrechen": "Cancel", "Abmelden": "Log out", "Admin": "Admin", "Adresse": "Address", "Aktiv": "Active", "Aktiv auf": "Active on",
    "Aktualisieren": "Refresh", "Aktualisiert": "Updated", "aktuell": "up to date", "alle": "all", "alle 5 s aktualisieren": "refresh every 5 s",
    "Alle Kacheln sind schon auf deinem Dashboard.": "All tiles are already on your dashboard.", "Alle laufenden Server": "All running servers",
    "Alle Server": "All servers", "Alle Server starten": "Start all servers", "Alle Server stoppen": "Stop all servers", "Alle Server updaten": "Update all servers",
    "Alle Server zusammen": "All servers combined", "Alle speichern": "Save all", "Alle starten": "Start all", "Alle stoppen": "Stop all", "Alle updaten": "Update all",
    "Alle Spiele": "All games", "Status aller Spiele-Bereiche": "Status of all game sections",
    "alten Ordner danach in den Papierkorb (sonst wird er in „…_alt_Datum“ umbenannt und bleibt liegen)": "move the old folder to the recycle bin afterwards (otherwise it is renamed to \"…_alt_date\" and kept)",
    "an und aus über mods.txt": "on/off via mods.txt", "Änderungen speichern": "Save changes", "Anlegen und installieren": "Create and install", "Anlegen": "Create",
    "Anpassen": "Customize", "Fertig": "Done", "Anzeigename": "Display name", "ARK gesamt": "ARK total", "ARK Spieler online": "ARK players online", "ARK-Verlauf": "ARK history",
    "ARK-Verwaltung": "ARK management", "Art": "Type", "Art der Datei": "File type", "auf Modrinth ansehen": "view on Modrinth", "Auf Update prüfen": "Check for update",
    "aus": "off", "an": "on", "aus (im Profil)": "off (in profile)", "Ausgewählte löschen": "Delete selected", "Ausgewähltes löschen": "Delete selected",
    "Ausgewähltes wiederherstellen": "Restore selected", "Auto Update an": "Auto update on", "Autor": "Author",
    "Autostart nach Neustart des Root-Servers": "Autostart after root server reboot", "Autostart nach Root-Neustart": "Autostart after root reboot", "Auto-Update": "Auto update",
    "Backup läuft…": "Backup running…", "Backup jetzt": "Backup now", "Backup zwischen Stopp und Start": "Backup between stop and start", "Backups": "Backups",
    "Backups an": "Backups on", "BattlEye an": "BattlEye on", "Beginn": "Start", "Behalten": "Keep", "Benutzer": "Users", "Bitte eine Datei wählen": "Please choose a file",
    "Bitte mindestens einen Server wählen": "Please choose at least one server", "Bitte zuerst ein Backup auswählen": "Please select a backup first",
    "by Lucania": "by Lucania", "Config-Backup jetzt": "Config backup now", "CPU und RAM des Servers": "Server CPU and RAM", "CPU-Kerne": "CPU cores",
    "CPU-Kerne (Monitor):": "CPU cores (monitor):", "CPU-Kerne stellt der Monitor ein, sobald er den Server verwaltet.": "The monitor sets CPU cores once it manages the server.",
    "Culture an": "Culture on", "Dafür brauchst du das Recht „Spieler“.": "You need the \"Players\" permission for this.",
    "Dafür brauchst du das Recht „Verwalten“.": "You need the \"Manage\" permission for this.", "Dafür brauchst du das Recht Servermanager.": "You need the server manager permission for this.",
    "Danach neu starten": "Restart afterwards", "Dashboard": "Dashboard", "Dashboard auf die Standard-Kacheln zurücksetzen?": "Reset the dashboard to the default tiles?",
    "Datei": "File", "Datei (.jar)": "File (.jar)", "Datei wählen": "Choose file", "Dateien": "Files", "Dateien hochladen": "Upload files", "Dateien prüfen": "Verify files",
    "Dateien prüfen (SteamCMD validate)": "Verify files (SteamCMD validate)", "Dateiname": "File name", "Dauer": "Duration",
    "Der Server ist aus. Änderungen an Whitelist, OPs und Bans gehen nur bei laufendem Server.": "The server is off. Whitelist, OP and ban changes only work while it is running.",
    "Der Server läuft. Mods ändern geht nur bei gestopptem Server.": "The server is running. Mods can only be changed while it is stopped.",
    "Der Server läuft. Speichern geht erst nach dem Stoppen, weil ARK die Datei beim Beenden überschreibt.": "The server is running. Saving only works after stopping, because ARK overwrites the file on shutdown.",
    "Der Server läuft. Viele Spiele lesen ihre Konfiguration nur beim Start, manche überschreiben sie beim Beenden.": "The server is running. Many games only read their config at startup, some overwrite it on shutdown.",
    "Die Konsole braucht das Recht „Verwalten“.": "The console needs the \"Manage\" permission.", "Die Passwörter stimmen nicht überein.": "The passwords do not match.",
    "Direkt": "Direct", "Eigene Datei hochladen": "Upload own file", "Einstellungen": "Settings", "Einstellungen & Weboberfläche": "Settings & web interface",
    "Einstellungen übernehmen von": "Copy settings from", "Ende": "End", "Entpacken": "Extract", "Erst das Spiel stoppen": "Stop the game first", "Erstellt": "Created",
    "Erstmals": "First seen", "Es gibt nur einen FS25 Dedicated Server pro Installation.": "There is only one FS25 dedicated server per installation.", "fehlt!": "missing!",
    "fertige Server-JAR (wird als server.jar benutzt)": "ready server JAR (used as server.jar)", "Filtern": "Filter", "freigeschaltet": "enabled",
    "FS25-Weboberfläche (dedicatedServer.exe) beenden?": "Stop the FS25 web interface (dedicatedServer.exe)?",
    "Für einen vorhandenen Server bitte ein installiertes Java wählen": "Please choose an installed Java for an existing server", "Game-Log": "Game log",
    "Game-Log (Chat, Beitritte, Stämme)": "Game log (chat, joins, tribes)", "Geändert": "Modified", "geplanter Neustart": "scheduled restart",
    "Gesteuert von:": "Controlled by:", "Größe": "Size", "Hänger-Erkennung nach": "Hang detection after", "Hänger-Erkennung": "Hang detection", "Hier ist noch kein Server eingetragen.": "No server added yet.",
    "Hinzufügen": "Add", "hinzugefügt": "added", "Ich akzeptiere die": "I accept the", "im Spielstand": "in savegame", "Installation": "Installation", "Installieren": "Install", "installiert": "installed",
    "ja, frei wählbar": "yes, freely selectable", "Je Server": "Per server", "Jetziger Ordner": "Current folder", "Kachel hinzufügen": "Add tile", "+ Kachel hinzufügen": "+ Add tile",
    "Kein laufender Server erreicht.": "No running server reached.", "keine": "none", "Keine Änderungen": "No changes",
    "Keine Kacheln. Über „Anpassen“ kannst du welche hinzufügen.": "No tiles. Use \"Customize\" to add some.", "lädt hoch…": "uploading…", "lädt…": "loading…",
    "Laufender Server:": "Running server:", "läuft": "running", "Läuft gerade nicht. Über „Weboberfläche starten“ einschalten.": "Not running. Turn it on with \"Start web interface\".",
    "Läuft seit": "Uptime", "läuft…": "running…", "Laufwerke": "Drives", "Laufzeit": "Uptime", "leer": "empty", "Liste aktualisieren": "Refresh list", "Liste hinzufügen": "Add list",
    "Lokale IP für RCON": "Local IP for RCON", "Löschen": "Delete", "Manager Logs (Monitor)": "Manager logs (monitor)", "Map-Datei": "Map file", "Map-Ordner": "Map folder",
    "Markiert, mit Strg+C kopieren.": "Selected, copy with Ctrl+C.", "Max. Spieler": "Max players", "Maximal (Xmx)": "Maximum (Xmx)", "Minecraft-Version": "Minecraft version",
    "Minecraft-Version (für die Mod-Suche)": "Minecraft version (for mod search)", "Mod hochladen": "Upload mod", "Mod-ID": "Mod ID", "Mod-Liste": "Mod list",
    "Mod-Liste in die Zwischenablage kopiert": "Mod list copied to clipboard", "Mod-Suche": "Mod search", "Mods": "Mods", "Mods der Vorlage übernehmen": "Copy the template's mods",
    "Mods übertragen": "Transfer mods", "Mods suchen": "Search mods", "Nachricht": "Message", "Nachricht an alle": "Message to all", "Nachricht senden": "Send message", "Name der neuen Datei:": "Name of the new file:",
    "Name des neuen Ordners:": "Name of the new folder:", "Netzwerk": "Network", "neu installieren": "install new", "Neu installieren / Loader wechseln": "Reinstall / change loader", "Neu laden": "Reload",
    "Neu starten": "Restart", "Neue Datei": "New file", "Neuen Server anlegen": "Create new server", "Neuer Benutzer": "New user", "Neuer Ordner": "New folder", "Neuer Server": "New server",
    "+ Neuer Server": "+ New server", "Neustart": "Restart", "Neustart abbrechen": "Cancel restart", "Neustart nötig": "Restart needed", "Neustart um": "Restart at", "nicht installiert": "not installed",
    "Nichts ausgewählt": "Nothing selected", "Nichts gefunden.": "Nothing found.", "niemand": "nobody", "Niemand online.": "Nobody online.", "Noch keine Sitzungen aufgezeichnet": "No sessions recorded yet",
    "noch nicht eingerichtet": "not set up yet", "offline": "offline", "OK": "OK", "Online · RCON antwortet nicht": "Online · RCON not responding", "Ordner": "Folder", "Ordner ist leer.": "Folder is empty.",
    "Passiv": "Passive", "Passwort": "Password", "Per Mod-ID hinzufügen": "Add by mod ID", "Ports aus Profil statt INI": "Ports from profile instead of INI", "Prüfen alle": "Check all", "Rechte": "Permissions",
    "Root-Auslastung": "Root usage", "Root-Server": "Root server", "Root-Server neu starten": "Restart root server", "Schließen": "Close", "Schnellaktionen": "Quick actions", "Senden": "Send",
    "Server entfernen": "Remove server", "Server Game Log": "Server game log", "Server herunterfahren": "Shut down server", "Server läuft nicht, kein Vergleich möglich": "Server not running, no comparison possible",
    "Server nicht erreichbar oder nicht im Monitor erfasst.": "Server not reachable or not tracked by the monitor.", "Server nicht gefunden.": "Server not found.", "Server online": "Servers online",
    "Server umziehen": "Move server", "Server zuerst stoppen": "Stop server first", "Servername in der Liste": "Server name in the list", "Speichern": "Save", "Speichern (Strg+S)": "Save (Ctrl+S)",
    "Spiele": "Games", "Spieler": "Players", "Spieler bannen?": "Ban player?", "Spieler gewarnt bei (min)": "Players warned at (min)", "Spieler online": "Players online", "Spieler suchen…": "Search players…",
    "Spieler und Server online": "Players and servers online", "Spieler vor Stopp warnen": "Warn players before stop", "Spieler vorher warnen": "Warn players beforehand", "Spieler warnen": "Warn players",
    "Spielzeit": "Playtime", "Spitze 24 h": "Peak 24 h", "Stand": "As of", "Standard wiederherstellen": "Restore default", "Start (Xms)": "Start (Xms)", "Startbefehl": "Start command", "Starten": "Start",
    "startet / RCON antwortet nicht": "starting / RCON not responding", "Startparameter": "Start parameters", "Status, Spieler, CPU, RAM, Knöpfe": "Status, players, CPU, RAM, buttons",
    "Status, Spieler, RAM, Laufzeit, Knöpfe": "Status, players, RAM, uptime, buttons", "SteamCMD (Update / Dateiprüfung)": "SteamCMD (update / file check)",
    "SteamCMD-Update zwischen Stopp und Start": "SteamCMD update between stop and start", "Steuern": "Control", "Stoppen": "Stop", "stoppt (Spieler werden gewarnt)…": "stopping (players are warned)…",
    "Stunden (während der Server läuft)": "hours (while the server is running)", "Suchen": "Search", "sucht…": "searching…", "Tabelle": "Table", "täglich neu starten um": "restart daily at",
    "Täglicher Neustart": "Daily restart", "über den Servermanager öffnen": "open via the server manager", "Übernehmen": "Apply", "Übertragen": "Transfer", "UE4SS (Mod-Loader)": "UE4SS (mod loader)",
    "UE4SS wird installiert…": "Installing UE4SS…", "Uhrzeit 1": "Time 1", "Uhrzeit 2 (optional)": "Time 2 (optional)", "Umzug starten": "Start move", "Unbekannte Kachel": "Unknown tile",
    "Ungespeicherte Änderungen verwerfen?": "Discard unsaved changes?", "Update beim Neustart": "Update on restart", "Update verfügbar": "Update available",
    "Update ist installiert, der Server läuft aber noch mit der alten Version": "Update is installed, but the server is still running the old version",
    "Update- und Neustart-Einstellungen": "Update and restart settings", "Updates macht der Servermanager über SteamCMD.": "The server manager installs updates via SteamCMD.",
    "Vollständige Sicherungen von Map und Stämmen": "Full backups of map and tribes", "Vom Monitor verwaltet": "Managed by the monitor", "vorhandenen Server übernehmen": "take over existing server",
    "Warnung vor Update": "Warning before update", "wartet": "waiting", "Weboberfläche öffnen": "Open web interface", "Weboberfläche starten": "Start web interface", "Weboberfläche stoppen": "Stop web interface",
    "Weboberfläche von Giants": "Giants web interface", "Welt speichern": "Save world", "Welt-Backup jetzt": "World backup now", "Weltstände behalten": "World saves to keep",
    "Wer gerade auf welchem Server ist": "Who is on which server right now", "Wilddinos löschen": "Wipe wild dinos", "Wilddinos nach Stopp löschen": "Wipe wild dinos after stop", "wird beendet…": "shutting down…",
    "wird geladen…": "loading…", "Wird gesendet…": "Sending…", "wird jetzt vom Monitor verwaltet": "is now managed by the monitor", "Wird nach der SteamCMD-Installation eingerichtet…": "Will be set up after the SteamCMD installation…",
    "Wochentage": "Weekdays", "z. B. 4G oder 20G": "e.g. 4G or 20G", "Zeit": "Time", "Zuletzt auf": "Last on", "Zuletzt gesehen": "Last seen", "zusätzlich beim täglichen Neustart": "additionally at the daily restart",
    "Konsole": "Console", "Log": "Log", "Logs": "Logs", "Spieler ": "Players ", "Server Management": "Server management", "Neustartplan": "Restart schedule", "Autostart & Erkennung": "Autostart & detection",
    "Absturzerkennung": "Crash detection", "Täglicher Neustart ": "Daily restart ", "Letztes Backup": "Last backup", "Gebannt": "Banned", "Operatoren (OP)": "Operators (OP)", "Online": "Online",
    "Kick": "Kick", "Ban": "Ban", "Entbannen": "Unban", "OP weg": "Remove OP", "entfernen": "remove", "Automatische Backups": "Automatic backups", "Vorhandene Backups": "Existing backups",
    "Arbeitsspeicher (Java)": "Memory (Java)", "Einstellung suchen…": "Search setting…", "Aktuelle Konfiguration": "Current configuration", "Benutzer ": "User ", "Kennwort": "Password",
    "Weboberfläche": "Web interface", "Spielname": "Game name", "Karte": "Map", "Version": "Version", "Status": "Status", "Server": "Server", "Ordner ": "Folder ", "Datenordner": "Data folder",
    "Backup-Ordner": "Backup folder", "Port": "Port", "Loader": "Loader", "Java": "Java", "Wochentag": "Weekday", "nicht warnen": "no warning", "Mo": "Mon", "Di": "Tue", "Mi": "Wed", "Do": "Thu",
    "Fr": "Fri", "Sa": "Sat", "So": "Sun", "Ja": "Yes", "Nein": "No", "OK ": "OK ", "Spiele ": "Games ", "Rechte ": "Permissions ", "Sprache": "Language", "Module": "Modules", "Module & Sprache": "Modules & language",
    "Neuer Benutzer ": "New user ", "Passwort ändern": "Change password", "Servermanager": "Server manager", "Umzug": "Move", "Neuer Minecraft-Server": "New Minecraft server",
    "Verwalten": "Manage", "Übersicht": "Overview", "Verwaltung": "Management", "Pfad": "Path", "nein": "no", "ja": "yes", "vorhanden": "present", "keiner": "none", "Letzter Absturz": "Last crash", "Manager meldet": "Manager reports", "Backups ": "Backups ", "Spieler vor Stopp warnen ": "Warn players before stop ", "aus (Server soll aus sein)": "off (server should be off)", "an (Monitor startet neu)": "on (monitor restarts)", "an (startet neu)": "on (restarts)", "an (Manager)": "on (manager)", "Server Status": "Server status", "Server Controls": "Server controls", "Installation ": "Installation ", "Benutzerkonto": "User account", "Spielerdaten": "Player data", "Sitzungen": "Sessions", "Verlauf": "History", "Gesamt": "Total", "Heute": "Today", "Woche": "Week", "Monat": "Month", "Durchschnitt": "Average", "Höchstwert": "Peak", "Spitze": "Peak", "Monitor": "Monitor", "nach": "after", "Steam": "Steam", "Nachricht ": "Message ", "Steuern ": "Control ", "Gespeichert": "Saved", "Gespeichert. Gilt beim nächsten Start.": "Saved. Takes effect on next start.",
    "Einstellungen gespeichert": "Settings saved", "erledigt": "done", "gestartet": "started", "Welt gespeichert": "World saved", "Nachricht gesendet": "Message sent", "Backup gestartet": "Backup started",
    "Weboberfläche läuft": "Web interface running", "Weboberfläche beendet": "Web interface stopped", "war schon aus": "was already off", "wird gespeichert und beendet": "saving and shutting down",
    "lief nicht": "was not running", "hart beendet": "killed", "Abgemeldet": "Logged out", "Anmelden": "Log in", "Benutzername": "Username", "Registrieren": "Register", "Einladungscode": "Invite code"
  };
  // Satzteile (fuer zusammengesetzte Texte und Meldungen vom Server); laengste zuerst
  const TEILE = [
    ["Der Servermanager schickt ausgewählte Ereignisse an einen Discord-Kanal. Webhook anlegen: in Discord Kanal bearbeiten → Integrationen → Webhooks → Neuer Webhook → Webhook-URL kopieren.", "The server manager sends selected events to a Discord channel. Create a webhook: in Discord edit channel → Integrations → Webhooks → New Webhook → Copy Webhook URL."],
    ["Discord-Benachrichtigungen", "Discord notifications"], ["Absendername", "Sender name"], ["Warnen ab weniger als … GB frei", "Warn below … GB free"], ["Test-Nachricht senden", "Send test message"], ["Webhook entfernen", "Remove webhook"],
    ["Webhook entfernen? Dann werden keine Discord-Nachrichten mehr gesendet.", "Remove the webhook? No more Discord messages will be sent."], ["Gespeichert, Test-Nachricht wird gesendet", "Saved, sending test message"],
    ["Absturz / Autostart", "Crash / autostart"], ["Hänger erkannt", "Hang detected"], ["Update fertig", "Update finished"], ["Fehler (Update, Backup, Installation)", "Errors (update, backup, installation)"],
    ["Server online", "Server online"], ["Server gestoppt", "Server stopped"], ["Wenig Speicherplatz", "Low disk space"], ["Sicherheit (gesperrte Logins)", "Security (blocked logins)"],
    ["Verwaltung (Server angelegt, entfernt, umgezogen, Module)", "Management (servers added, removed, moved, modules)"], ["Webhook-URL", "Webhook URL"],
    ["Das ist keine Discord-Webhook-Adresse", "This is not a Discord webhook address"],
    ["Jeder freigeschaltete Benutzer sieht das Dashboard und die Root-Auslastung. Ein Spiel-Recht (ARK, Minecraft, Palworld, FS25, 7D2D, Subnautica) gibt vollen Zugriff auf dieses Spiel: Spieler, Nachrichten, Starten/Stoppen, Einstellungen, Backups, Mods und Dateien. Start-Passwörter (beim Anlegen oder Zurücksetzen durch den Admin) stehen hier, bis der Benutzer sein Passwort selbst ändert.", "Every enabled user sees the dashboard and root usage. A game permission (ARK, Minecraft, Palworld, FS25, 7D2D, Subnautica) gives full access to that game: players, messages, start/stop, settings, backups, mods and files. Start passwords (set by the admin when creating or resetting) are shown here until the user changes their password."],
    ["= alles, dazu Benutzerverwaltung, Root-Server neu starten sowie Server anlegen, umziehen und entfernen", "= everything, plus user management, restarting the root server and adding, moving and removing servers"],
    ["Root-Neustart, Benutzer, Server anlegen/umziehen/entfernen", "Root restart, users, add/move/remove servers"], ["Nur für Admins", "Admins only"],
    ["Über den Servermanager wirst du automatisch als Admin angemeldet, auch von außerhalb, wenn der Servermanager dort erreichbar ist.", "Via the server manager you are logged in as admin automatically, also from outside if the server manager is reachable there."],
    ["Spielstände, Karte, Mods und alle Spieleinstellungen änderst du in der Giants-Weboberfläche.", "Savegames, map, mods and all game settings are changed in the Giants web interface."],
    ["Die Spiel-Ports (UDP) müssen in der Windows-Firewall und gegebenenfalls am Router freigegeben sein.", "The game ports (UDP) must be open in the Windows firewall and, if needed, on the router."],
    ["Neue Ports müssen in der Firewall und gegebenenfalls am Router freigegeben werden. RCON wird automatisch eingerichtet.", "New ports must be opened in the firewall and, if needed, on the router. RCON is set up automatically."],
    ["Neue Ports bitte in Firewall und Router freigeben.", "Please open new ports in the firewall and router."],
    ["Es gibt nur einen FS25 Dedicated Server pro Installation. Den Dedicated Server lädst du mit deiner Lizenz bei Giants herunter und installierst ihn vorher:", "There is only one FS25 dedicated server per installation. Download the dedicated server with your license from Giants and install it first:"],
    ["Palworld wird über SteamCMD installiert (rund 6 GB). REST-API und RCON werden danach automatisch eingerichtet (Port+1 und Port+17365).", "Palworld is installed via SteamCMD (about 6 GB). REST API and RCON are set up automatically afterwards (port+1 and port+17365)."],
    ["7 Days to Die wird über SteamCMD installiert (rund 15 GB). Telnet wird danach automatisch auf Port−18800 eingerichtet.", "7 Days to Die is installed via SteamCMD (about 15 GB). Telnet is set up automatically afterwards on port−18800."],
    ["Nitrox muss im Ordner schon entpackt sein. Für jeden Spielstand legt der Manager eine eigene Aufgabe an. Der Port steht in der server.cfg des Spielstands.", "Nitrox must already be extracted in the folder. The manager creates a separate task for each savegame. The port is in the savegame's server.cfg."],
    ["Startbefehl (vom Monitor gebaut)", "Start command (built by the monitor)"], ["GB-Verbrauch für Neustart", "GB usage for restart"],
    ["Threads 0 bis 31. Leer = alle. Gilt sofort und bei jedem Start.", "Threads 0 to 31. Empty = all. Applies immediately and on every start."],
    ["Eigener Cluster-Ordner", "Custom cluster folder"], ["Cluster-Ordner", "Cluster folder"], ["(geprüft ", "(checked "],
    ["SteamCMD prüft alle Serverdateien und lädt fehlende oder kaputte neu (validate)", "SteamCMD checks all server files and re-downloads missing or broken ones (validate)"],
    ["Schickt eine Chat-Nachricht (ServerChat) an die laufenden Server.", "Sends a chat message (ServerChat) to the running servers."],
    ["RCON wird vom Servermanager gebraucht und sollte an bleiben.", "RCON is needed by the server manager and should stay on."],
    ["Gesichert werden Welt, server.properties, OPs, Whitelist, Bans und config. Die Welt ist groß, ein Backup dauert einige Minuten.", "World, server.properties, OPs, whitelist, bans and config are backed up. The world is large, a backup takes a few minutes."],
    ["Gesichert werden Spielstand und Konfiguration.", "Savegame and configuration are backed up."], ["Noch keine Backups in", "No backups yet in"],
    ["Mods (.jar) landen im Ordner mods. Ausschalten benennt die Datei in .disabled um.", "Mods (.jar) go into the mods folder. Turning one off renames the file to .disabled."],
    ["Paper/Spigot: Plugins (.jar) landen im Ordner plugins.", "Paper/Spigot: plugins (.jar) go into the plugins folder."], ["Neue Mods findest du unter", "Find new mods under"],
    ["Mod oder Plugin suchen (Modrinth), z. B. JEI, Waystones, EssentialsX…", "Search mod or plugin (Modrinth), e.g. JEI, Waystones, EssentialsX…"],
    ["Server ist aus.", "Server is off."], ["Server ist aus", "Server is off"], ["Server läuft nicht.", "Server is not running."], ["Spiel läuft nicht.", "Game is not running."],
    ["Texte in Anführungszeichen lassen, z. B.", "Keep texts in quotes, e.g."], ["Das Admin-Passwort wird hier nicht angezeigt.", "The admin password is not shown here."],
    ["Der Server läuft. Speichern geht erst nach dem Stoppen, weil Palworld die Datei beim Beenden überschreibt.", "The server is running. Saving only works after stopping, because Palworld overwrites the file on shutdown."],
    ["Hochladen geht mit .pak oder .zip. Der Manager erkennt PAK-Mods, Lua-Mods (Scripts\\main.lua) und ZIPs mit Pal-Ordnerstruktur und legt sie an die richtige Stelle. Ausgeschaltete PAK-Mods liegen in ~mods_aus. Mit ⚙ öffnest du die Einstellungsdatei eines Mods.", "Upload .pak or .zip. The manager detects PAK mods, Lua mods (Scripts\\main.lua) and ZIPs with a Pal folder structure and puts them in the right place. Disabled PAK mods are kept in ~mods_aus. Use ⚙ to open a mod's settings file."],
    ["Kick, Ban und Admin-Rechte gehen im Spiel selbst über das Admin-Passwort.", "Kick, ban and admin rights are handled in-game via the admin password."],
    ["Klicken zum Anzeigen", "Click to show"], ["enthält .dll", "contains .dll"],
    ["FS25-Mods sind .zip-Dateien im Ordner mods. Welche Mods ein Spielstand benutzt, stellst du in der Giants-Weboberfläche ein (Spielstand/Mods). „aktiv“ heißt: im aktuellen Spielstand eingetragen.", "FS25 mods are .zip files in the mods folder. Which mods a savegame uses is set in the Giants web interface (savegame/mods). \"active\" means: listed in the current savegame."],
    ["Mods als .zip hochladen, der Ordner mit der ModInfo.xml landet in Mods. Ausgeschaltete Mods liegen in Mods_deaktiviert. Mit ⚙ öffnest du die Einstellungsdateien eines Mods.", "Upload mods as .zip; the folder with ModInfo.xml goes into Mods. Disabled mods are kept in Mods_deaktiviert. Use ⚙ to open a mod's settings files."],
    ["Mindestens ein Mod bringt eigenen Code (.dll) mit, aber EAC ist an. Solche Mods laufen nur mit EACEnabled = false (Einstellungen).", "At least one mod ships its own code (.dll), but EAC is on. Such mods only run with EACEnabled = false (settings)."],
    ["Kick und Ban gehen über die Konsole, z. B. kick Name. Die Liste wird jede Minute aktualisiert.", "Kick and ban via the console, e.g. kick Name. The list refreshes every minute."],
    ["Änderungen an der server.cfg gelten beim nächsten Start. Server- und Admin-Passwort werden hier nicht angezeigt.", "Changes to server.cfg take effect on the next start. Server and admin passwords are not shown here."],
    ["Diese Pläne führt der Servermanager aus. Häkchen bei „Neustart um“ = täglicher Neustart aktiv. Spieler werden vor dem Neustart zu den Warnzeiten aus dem Profil gewarnt (Standard 30, 15, 10, 5 … 1 min).", "The server manager runs these schedules. Tick \"Restart at\" = daily restart active. Players are warned before the restart at the profile's warning times (default 30, 15, 10, 5 … 1 min)."],
    ["Backups als ZIP, gleiches Format wie beim Manager. Bei Servern, die der Monitor verwaltet, macht er sie selbst (nur solange der Server läuft). Zurückspielen unten unter „World Backup Management“.", "Backups as ZIP, same format as the manager. For servers managed by the monitor it creates them itself (only while the server runs). Restore below under \"World Backup Management\"."],
    ["Bearbeitbar, weil der Monitor diesen Server verwaltet. Änderungen gelten beim nächsten Start.", "Editable because the monitor manages this server. Changes take effect on the next start."],
    ["Suche per Name durchsucht alle Mods, die auf deinen Servern schon bekannt sind. Neue Mods findest du per Mod-ID (wie „Direct Mod ID“ im Manager). Die freie Namenssuche über ganz CurseForge sperrt CurseForge für unseren Schlüssel.", "Name search covers all mods already known on your servers. Find new mods by mod ID (like \"Direct Mod ID\" in the manager). CurseForge blocks free name search across all of CurseForge for our key."],
    ["Oder eine Mod-Liste einfügen, Format wie im Manager: ModName,ModID,URL;ModName,ModID,URL", "Or paste a mod list, same format as in the manager: ModName,ModID,URL;ModName,ModID,URL"],
    ["Zum Umstellen vorher im Manager bei diesem Server Auto-Update, Neustartplan und Autostart ausschalten.", "Before switching, turn off auto update, restart schedule and autostart for this server in the manager."],
    ["Diesen Plan führt der Monitor aus: Er warnt die Spieler zu den Warnzeiten und stoppt zur Uhrzeit.", "The monitor runs this schedule: it warns players at the warning times and stops at the set time."],
    ["Profil-Sicherungen beim Betreten und Verlassen des Servers (Engramme, Level, Prägungen)", "Profile backups when joining and leaving the server (engrams, levels, imprints)"],
    ["Sicherungen von GameUserSettings.ini und Game.ini", "Backups of GameUserSettings.ini and Game.ini"], ["Hinweis: -PublicIPForEpic steht unter Command Line im Custom Command.", "Note: -PublicIPForEpic is under Command Line in the custom command."],
    ["weicht vom laufenden Server ab (z. B. nach Änderungen, gilt beim nächsten Start)", "differs from the running server (e.g. after changes, applies on next start)"], ["✓ identisch mit dem laufenden Server", "✓ identical to the running server"],
    ["Änderungen gelten beim nächsten Start. Vor dem Speichern wird die alte Fassung in _ini_verlauf gesichert.", "Changes take effect on the next start. The old version is saved to _ini_verlauf before saving."],
    ["Der Monitor legt den Server an, übernimmt die Einstellungen eines bestehenden Servers als Vorlage und installiert ARK über SteamCMD (rund 12 GB). Der neue Server wird vom Monitor verwaltet. Ports im Bereich 7800 bis 7940 sind in Firewall und VPS-Weiterleitung schon freigegeben.", "The monitor creates the server, copies the settings of an existing server as a template and installs ARK via SteamCMD (about 12 GB). The new server is managed by the monitor. Ports 7800 to 7940 are already open in the firewall and VPS forwarding."],
    ["„Mod-Daten aktualisieren“ holt Name, Autor, Datum und Download-Link von CurseForge.", "\"Update mod data\" fetches name, author, date and download link from CurseForge."],
    ["Ausgeschaltete Spiele verschwinden aus Menü, Dashboard und Rechten, und der Servermanager überwacht ihre Server nicht mehr. Die Server selbst und ihre Dateien bleiben unverändert.", "Disabled games disappear from the menu, dashboard and permissions, and the server manager stops monitoring their servers. The servers and their files stay unchanged."],
    ["Module speichern", "Save modules"],
    ["Neue Konten erscheinen hier als „wartet“. Haken setzen und speichern, um sie freizuschalten.", "New accounts appear here as \"waiting\". Tick and save to enable them."],
    ["Jeder freigeschaltete Benutzer sieht das Dashboard und die Root-Auslastung. Die Spiel-Rechte (ARK, Minecraft, Palworld, FS25, 7D2D, Subnautica) schalten die jeweiligen Bereiche frei, die übrigen Rechte gelten innerhalb dieser Spiele. Start-Passwörter (beim Anlegen oder Zurücksetzen durch den Admin) stehen hier, bis der Benutzer sein Passwort selbst ändert.", "Every enabled user sees the dashboard and root usage. The game permissions (ARK, Minecraft, Palworld, FS25, 7D2D, Subnautica) unlock the respective sections; the other permissions apply within those games. Start passwords (set by the admin when creating or resetting) are shown here until the user changes their password."],
    ["= Spielerliste mit IDs und Sitzungen ·", "= player list with IDs and sessions ·"], ["= Chat an Server senden ·", "= send chat to servers ·"],
    ["= Starten, Stoppen, Speichern, Update, Wilddinos ·", "= start, stop, save, update, wild dinos ·"], ["= Server-Einstellungen, Server vom Monitor verwalten lassen, CPU-Kerne ·", "= server settings, let the monitor manage servers, CPU cores ·"],
    ["= alles plus Benutzerverwaltung", "= everything plus user management"], ["Wirklich alle Module ausschalten?", "Really turn off all modules?"],
    ["Melde dich mit deinem Konto an.", "Sign in with your account."], ["Neues Konto anlegen", "Create new account"], ["Noch kein Konto?", "No account yet?"],
    ["Der Server muss gestoppt sein und bleibt während des Umzugs gesperrt. Der Ordner wird kopiert, danach werden Anzahl und Größe aller Dateien verglichen. Erst wenn alles stimmt, trägt der Manager den neuen Pfad ein. Auf demselben Laufwerk wird nur verschoben.", "The server must be stopped and stays locked during the move. The folder is copied, then the number and size of all files are compared. Only if everything matches does the manager switch to the new path. On the same drive it is simply moved."],
    ["Gelöschte Dateien landen im Papierkorb des Root-Servers. Beim Speichern im Editor wird die vorherige Fassung im Dateiverlauf aufgehoben.", "Deleted files go to the root server's recycle bin. Saving in the editor keeps the previous version in the file history."],
    ["Gewarnt wird im Chat 30, 15, 10, 5, 4, 3, 2 und 1 Minute vorher (soweit die Vorwarnzeit reicht).", "Players are warned in chat 30, 15, 10, 5, 4, 3, 2 and 1 minute before (as far as the warning time allows)."],
    ["Spieler werden 15, 10, 5 und 1 Minute vorher im Chat gewarnt.", "Players are warned in chat 15, 10, 5 and 1 minute before."],
    ["Änderungen gelten beim nächsten Start.", "Changes take effect on the next start."], ["Gilt beim nächsten Start.", "Takes effect on the next start."],
    ["Bitte den Server zuerst stoppen", "Please stop the server first"], ["Keine Berechtigung", "No permission"], ["Server nicht gefunden", "Server not found"],
    ["Spieler werden gewarnt", "players are warned"], ["in den Papierkorb verschoben", "moved to the recycle bin"], ["hochgeladen", "uploaded"],
    ["eingeschaltet", "turned on"], ["ausgeschaltet", "turned off"], ["deaktiviert", "disabled"], ["aktiviert", "enabled"],
    ["Root-Neustart", "Root restart"], ["Neustart geplant um", "Restart scheduled at"], ["Läuft noch:", "Still running:"], ["Alle Server sind aus.", "All servers are off."],
    ["Server online", "servers online"], ["Spieler online", "players online"], ["GB frei", "GB free"], ["belegt", "used"], ["Linien = letzte 30 min", "lines = last 30 min"],
    ["läuft seit", "running for"], ["davon ARK:", "of which ARK:"], ["Servern", "servers"], ["Stand ", "As of "], ["Erstellt ", "Created "], ["Letzter Login ", "Last login "],
    ["Start-Passwort", "Start password"], ["min ohne Antwort", "min without response"], 
    ["(du)", "(you)"], ["Umzug nach", "Move to"], ["Installation läuft", "Installation running"], ["Backup fehlgeschlagen", "Backup failed"], ["Update fehlgeschlagen", "Update failed"],
    ["Mod-Suche", "Mod search"], ["Gesucht wird passend zu Loader und Version dieses Servers", "Searching for this server's loader and version"],
    ["nur Mods, die auf dem Server laufen. Abhängigkeiten werden angezeigt, aber nicht automatisch installiert.", "only mods that run on the server. Dependencies are shown but not installed automatically."],
    ["Downloads", "downloads"], ["Benötigt zusätzlich", "Also requires"], ["wirklich löschen?", "really delete?"], ["löschen?", "delete?"], ["entfernen?", "remove?"], ["umziehen?", "move?"],
    ["Wie viele Minuten Vorwarnung?", "How many minutes of warning?"], ["Achtung:", "Warning:"], 
    ["eine Ebene hoch", "one level up"], ["Serverordner", "Server folder"], ["Datenordner", "Data folder"], ["Ordner ist leer.", "Folder is empty."]
  ];
  const MUSTER = [[/(\d\d:\d\d) Uhr/g, "$1"], [/(\d+) Spieler\b/g, "$1 players"], [/(\d+) % von (\d+) GB/g, "$1 % of $2 GB"], [/\bNetzwerk /g, "Network "], [/(\d+) von (\d+) Mods aktiv/g, "$1 of $2 mods active"], [/(\d+) T (\d+) h/g, "$1 d $2 h"], [/(\d+) Tage/g, "$1 days"], [/(\d+) Stunden/g, "$1 hours"], [/(\d+) von (\d+) aktiv/g, "$1 of $2 active"], [/(\d+) Stück/g, "$1 items"]];
  const NIE = new Set(["SCRIPT", "STYLE", "PRE", "CODE", "TEXTAREA", "INPUT"]);
  let sprache = localStorage.getItem("nw_sprache") || "en";   // Hauptsprache Englisch; Deutsch pro Benutzer umschaltbar
  const teileSort = TEILE.slice().sort((a, b) => b[0].length - a[0].length).filter(([d]) => d.length >= 4);
  function uebersetze(text) {
    if (/\n/.test(text)) text = text.replace(/\s+/g, " ");
    const t = text.trim(); if (!t) return text;
    if (Object.prototype.hasOwnProperty.call(EXAKT, t)) return text.replace(t, EXAKT[t]);
    let n = text; for (const [d, e] of teileSort) if (n.includes(d)) n = n.split(d).join(e);
    for (const [re, e] of MUSTER) n = n.replace(re, e);
    return n;
  }
  function ausgenommen(el) { for (let e = el; e && e !== document.body; e = e.parentElement) { if (NIE.has(e.tagName) || (e.classList && (e.classList.contains("sm-log") || e.classList.contains("kein-i18n"))) || e.isContentEditable) return true; } return false; }
  function knoten(n) {
    if (sprache !== "en") return;
    if (n.nodeType === 3) { if (n.parentElement && !ausgenommen(n.parentElement)) { const a = n.nodeValue, b = uebersetze(a); if (a !== b) n.nodeValue = b; } return; }
    if (n.nodeType !== 1 || ausgenommen(n)) return;
    for (const at of ["placeholder", "title"]) { const v = n.getAttribute && n.getAttribute(at); if (v) { const w = uebersetze(v); if (w !== v) n.setAttribute(at, w); } }
    const w = document.createTreeWalker(n, NodeFilter.SHOW_TEXT | NodeFilter.SHOW_ELEMENT);
    let k; while ((k = w.nextNode())) { if (k.nodeType === 3) { if (!ausgenommen(k.parentElement)) { const a = k.nodeValue, b = uebersetze(a); if (a !== b) k.nodeValue = b; } }
      else for (const at of ["placeholder", "title"]) { const v = k.getAttribute(at); if (v) { const x = uebersetze(v); if (x !== v) k.setAttribute(at, x); } } }
  }
  const beob = new MutationObserver(ms => { if (sprache !== "en") return; for (const m of ms) { if (m.type === "characterData") knoten(m.target); else m.addedNodes.forEach(knoten); } });
  function starte() { document.documentElement.lang = sprache; if (sprache === "en") knoten(document.body); beob.observe(document.body, { childList: true, subtree: true, characterData: true }); }
  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", starte); else starte();
  window.nwSprache = () => sprache;
  window.nwSetzeSprache = (s, neuLaden) => { if (s === sprache) return; localStorage.setItem("nw_sprache", s); sprache = s; if (neuLaden !== false) location.reload(); };
  window.nwT = uebersetze;
})();
