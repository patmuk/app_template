app-title = Todos
start-failed = Die App konnte ihre Daten nicht öffnen: { $reason }

# The start-failed screen: what to do, per reason the open failed.
start-failed-storage-full = Der Speicher des Geräts ist voll. Gib etwas Platz frei und versuche es dann noch einmal.
start-failed-no-access = Die App kommt gerade nicht an ihre Daten. Entsperre das Gerät oder starte es neu, prüfe, ob die App ihren Speicher nutzen darf, und versuche es dann noch einmal.
start-failed-unreadable = Die Daten der App lassen sich nicht lesen. Du kannst neu beginnen: Die App startet leer und legt die alten Daten auf diesem Gerät beiseite.
start-failed-newer-version = Die Daten der App wurden von einer neueren Version der App gespeichert. Aktualisiere die App, um sie zu öffnen.
start-failed-bug = Die App konnte wegen eines Fehlers in der App nicht öffnen. Bitte melde ihn, mit dem Fehlertext unten.
start-failed-other = Etwas hat die App daran gehindert, ihre Daten zu öffnen.
try-again = Noch einmal versuchen
start-fresh = Neu beginnen
copy-error = Fehlertext kopieren
start-fresh-confirm-title = Neu beginnen?
start-fresh-confirm = Die App startet leer. Deine alten Daten gehen nicht verloren: Sie bleiben auf diesem Gerät beiseitegelegt.
not-set-aside = Die Daten konnten nicht beiseitegelegt werden: { $reason }
cancel = Abbrechen

# The sample app's texts.
new-todo = Was ist zu tun?
add = Hinzufügen
no-todos = Nichts zu tun.
open-todos = { $count ->
    [one] { $count } offenes Todo
   *[other] { $count } offene Todos
}
rename = Umbenennen
delete = Löschen
clear-done = Erledigte entfernen
save = Sichern
title-empty = Ein Todo braucht einen Titel.
title-too-long = Ein Titel hat höchstens { NUMBER($max) } Zeichen.
