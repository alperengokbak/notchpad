# Changelog

## 1.11.0

- **Volume bar.** The volume bar in the Music widget now changes the volume of Apple Music or Spotify, and the Mac's own volume stays where it is. You can turn the music down during a call and still hear the other person. If you change the volume in Music itself, the bar follows within two seconds. When the app is closed, the bar is grey.

## 1.10.2

- **Quick note.** When you went back to an earlier line and typed, the cursor jumped to the end of the note after one letter and the rest of your typing landed there. It now stays where you're typing.

## 1.10.1

I went through all of Notchpad's code looking for security problems. These are the fixes.

- **Safer if you build it yourself.** An app made with `scripts/build.sh` let other programs on the same Mac attach to it and use its permissions, such as Calendar and Camera. Release builds no longer allow that, and test builds now count as a separate app. The downloads on GitHub and Homebrew never had this problem.
- **Calendar links can't slow Notchpad down.** One badly made event in a published calendar could keep the Outlook widget busy for a long time. Notchpad now reads it at once, and it stops if a calendar is larger than 10 MB or takes more than 10 seconds.
- **Clipboard history.** When you remove the Clipboard widget, Notchpad asks if you also want to delete the copies it saved. It also skips copies made in more password managers, including Dashlane, LastPass, Proton Pass, NordPass, Enpass and Strongbox.
- **Smaller changes.** Join always uses a secure (https) link, song covers from Spotify are only downloaded over https, and "Add new screenshots to the shelf" only takes pictures, PDFs and screen recordings.

## 1.10.0

- **Microsoft sign-in removed.** The Outlook widget reads your published calendar link and nothing else. "Use my organisation's app…" and "Sign in with Microsoft" are gone, together with the code behind them. If you signed in with an older version, that sign-in is no longer used, and you can delete "Notchpad Outlook sign-in" in Keychain Access.

## 1.9.0

- **Lock Screen settings in the menu.** Right-click the panel and open "Lock Screen" to see the same rows as System Settings: how long until the display turns off on battery and on the power adapter, and when a password is needed after the screen saver or display off. You can change the two display times from the menu. macOS asks for your administrator password each time. The password delay is shown only, because macOS wants your login password to change it. "Change in System Settings…" opens that page. The battery row is hidden on a Mac without a battery.

## 1.8.2

- **Fixed:** the "Use my organisation's app…" window in 1.8.1 had no boxes to paste the two IDs into. It now shows both, with labels.

## 1.8.1

- **Outlook for work accounts that can't publish.** Some companies only let you publish "busy" times, so the calendar link has no meeting details. In that case, ask your IT team to register an app for Notchpad in Microsoft Entra (single directory, redirect URI `notchpad://auth` as "Public client/native", Microsoft Graph delegated permission Calendars.Read). Then right-click the Outlook widget, choose "Use my organisation's app…", paste the Application (client) ID and the Directory (tenant) ID (or your company's domain), and click "Sign in with Microsoft". Your meetings then come straight from Microsoft, with their full details.

## 1.8.0

- **Outlook widget.** A new widget for your Outlook meetings today, for when they live in Outlook and not in the Calendar app. Add it with "Edit widgets…" → "Add widget" → Outlook. In Outlook on the web, go to Settings → Calendar → Shared calendars, publish your calendar with "Can view all details" and copy the ICS link. Then click "Paste calendar link" in the widget. It shows what's next (green while a meeting is on), a camera button to join Teams or Zoom, and a click on a meeting shows its time, place, organiser and notes. It checks for changes every 5 minutes while the panel is open.
- **Details for read-only events.** Clicking an event from a calendar you can't change (a subscription, for example) in Next now shows its place, organiser and notes too.

## 1.7.0

- **Pin files on the shelf.** Hover a file and click the orange pin to keep it on the shelf. A pinned file stays after you drag it into an email or a website's upload box, so a CV or a form you send again and again is always one drag away. Pinned files come first and show a small pin; "Clear shelf" leaves them alone, and "Unpin all" is in the Shelf's right-click menu.

## 1.6.1

- **External monitors.** The settings menu has a new "Show on" list. "Screen with the mouse" makes Notchpad follow the pointer between the MacBook notch and your monitor, or you can keep it on one screen. The old "Show on the main display" switch only worked when the monitor was set as the main display in System Settings, so it often did nothing.
- **New launch video** showing the volume bar, the right-click menus and a second tab of widgets.

## 1.6

- **Volume bar.** The Music widget has a volume bar for the Mac's own sound, so it works with any app that plays audio. Drag it and the sound changes as you drag. Click the speaker to mute. In the Medium size it sits under the song title, and in the Small size it stands upright on the right.
- **Right-click a widget for its actions.** Each widget now has its own menu: add the song to an Apple Music playlist or to your library, favourite it or copy its link; open, copy or AirDrop the files on the shelf; join the next meeting from its Zoom, Teams or Meet link; save the quick note to Apple Notes; pause the clipboard history; flip the Mirror image. The full list is in the README under "Right-click a widget".

## 1.5.3

- **Security.** Notchpad now runs with Apple's Hardened Runtime, so other programs can't slip their own code into it and use its camera, calendar or reminders access. Test-only launch options are gone from the downloadable app, the update check only opens Notchpad's own release pages, and the clipboard history skips copies made in password managers.

## 1.5.2

- **Mirror works again after a call.** If Teams, Zoom or another app takes over the camera (for example while you share your screen), the Mirror now says "Camera is busy" and starts again when you click it. Before, it could stay blank until you restarted Notchpad.
- **Re-adding widgets.** When the tab you're on is full, a widget you click in the gallery now goes to another tab that has room before Notchpad makes a new one.

## 1.5.1

- **Adding widgets when a tab is full.** Clicking a widget in the gallery while the tab has no room now puts it on a new tab, and the gallery tells you. Before, nothing happened.
- **Reset tabs and widgets.** A new item in the settings menu takes you back to the single Home tab of a first launch. Your shelf, notes and settings stay.

## 1.5

- **Works without a notch.** On a Mac without a notch, Notchpad draws a small black notch in the middle of the menu bar and opens from there. With an external monitor as your main screen, switch on "Show on the main display" to use it there.
- **World clock widget.** The time in the cities you choose, with how far ahead or behind they are and "Tomorrow" when it's already past midnight there.
- **Quick note widget.** Click it and type a short note. It's saved as you type and stays until you clear it.
- **Screenshots to the shelf.** Switch on "Add new screenshots to the shelf" and every screenshot you take waits there, ready to drag into an email or a document.
- **Focus history.** The Focus widget shows how many minutes you focused today and this week.

## 1.4.1

- **Move widgets between tabs.** In edit mode, drag a widget onto another tab's name. It moves to that tab and the panel shows it there.

## 1.4

- **Clipboard widget.** The last 30 things you copied: text, links and pictures. Click one to copy it again. It skips anything a password manager marks as secret, and it only watches the clipboard while the widget is on one of your tabs.
- **Recent files widget.** The files you opened in the last week. Click to open one, drag it into another app, or show it in Finder.
- **Update check.** When a newer Notchpad is out, the gear gets a blue dot and the settings menu says "Update available". It checks GitHub once a day, and you can turn that off.
- **Reorder your shortcuts.** Drag an icon in the Shortcuts widget onto another one to change the order.
- **Fixes.** The music progress bar no longer jumps to 0:00 when you pause in Apple Music, and "Launch at login" now tells you when macOS needs your approval.

## 1.3

- **Mirror widget.** Check how you look before a call. Click the widget and it shows your camera like a mirror; click again, close the panel or switch tabs and the camera turns off. It never turns on by itself.
- **Swipe to change songs.** With the pointer over the notch, open or closed, swipe two fingers left for the next song or right for the previous one.
- **Charging on the closed notch.** Plug in the charger and a green bolt with your battery level shows beside the notch for a few seconds.
- **Shelf options.** Show the newest files first, or stop the panel from opening when you drag a file towards the notch.

Each of the last three has an on/off switch in the settings menu (the gear, or right-click).

## 1.2

- **Shortcuts widget.** One-click icons for the apps, shortcuts and folders you use most. Add it from the widget gallery, then click the Add tile after the last icon to pick an app, one of your shortcuts from the Shortcuts app, or a folder such as Google Drive's "My Drive". Drop files on a folder icon to copy them into it.

## 1.1

- **Add, change and delete reminders and events from the panel.** Click + to add one, or click a reminder or event to change it. To delete one without completing it, hover it, click the trash icon, then click Delete.
- **Every reminder in one list.** The Reminders widget now shows all your reminders, not only the first four, and you can scroll through them.
- **Any focus length.** Use − and + (5 to 180 minutes), or click the number and type a length such as 40, 1:30 or 1h15.
- **Jump around in a song.** Drag the white dot on the progress bar, or click anywhere on the bar.
- **Background image.** Pick a picture for the open panel. It fills the panel, stays behind the buttons, and is darkened so the text is easy to read.
- **Settings button.** A gear at the top right of the open panel opens the same menu as a right-click.
- **Tidier tabs.** A new tab goes right after the last one instead of jumping to the other side of the notch, and a tab you just added can be deleted straight away.
- **Simpler first launch.** New installs start with one Home tab. You can add a Reminders or Tailscale tab yourself in edit mode.
