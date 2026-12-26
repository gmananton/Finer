<p align="center">
  <img src="Resources/IconPreview.png" width="128" height="128" alt="Finer">
</p>

<h1 align="center">Finer</h1>

<p align="center"><strong>Make Finder finer.</strong></p>

Finer is a small macOS menu-bar utility that makes Finder more convenient:

- **⌘Tab** — a switcher for every window with previews, including multiple windows of the same app.
- **Path bar** — an editable address for the active folder.
- **Selection size** — the total size of the selected files and folders.
- **Name conflicts** — Keep Both, Skip, Stop, and Replace directly in Finder’s dialog, plus Esc to cancel the whole operation.
- **Delete and ⇧Delete** — move the selection to the Trash or ask Finder to delete it immediately.
- **Create** — a Finder context submenu for new folders and empty files.

The interface is available in **English, Russian, German, French, Spanish, Portuguese, Japanese, and Simplified Chinese**. Choose a language in Finer’s menu under **Language**; **System** follows the macOS language selected for the app.

Finer runs on top of Finder and does not modify it. The app is written in Swift/AppKit, has no third-party dependencies, and makes no network requests or collects telemetry.

![Finer window switcher](docs/screenshots/switcher.png)

*The Finer window switcher. All screenshots use test windows and files.*

## Download and install

[Finer 1.3.0](https://github.com/gmananton/Finer/releases/tag/v1.3.0) runs natively on Apple Silicon and Intel Macs with macOS 13 or later. The [ZIP archive](https://github.com/gmananton/Finer/releases/download/v1.3.0/Finer-1.3.0.zip) contains `Finer.app` and the source code. You can verify the download with the [SHA-256 checksum](https://github.com/gmananton/Finer/releases/download/v1.3.0/Finer-1.3.0.zip.sha256).

1. Download and unpack the archive. If Finer is running, quit it. Move `Finer.app` to Applications, replacing the previous version.
2. Open Finer. A smile-slider icon appears in the menu bar. Finer saves each feature setting independently. Launch at login is available in the Finer menu.
3. The build is signed locally, without Apple notarization. If macOS will not open the downloaded app, right-click it and choose **Open**, or go to **System Settings** → **Privacy & Security**, scroll down to Finer, and click **Open Anyway**. On some macOS versions you may need this command instead:

   ```bash
   xattr -dr com.apple.quarantine /Applications/Finer.app
   ```

4. To use the path bar and selection size, allow Finer to control Finder: **System Settings** → **Privacy & Security** → **Automation** → Finer → Finder. Finer may ask for access on first launch; if you declined, enable it here and choose **Connect Finder** in the Finer menu.
5. For the four buttons, the window switcher and the Delete shortcuts, enable Finer under **Accessibility** (in macOS 27 this section is called **Device Control and Data Access**).
6. For thumbnails in the window switcher, enable Finer under **Screen & System Audio Recording**. Without this permission, the switcher still works, but it shows app icons instead of window previews and adds a hint at the bottom of the panel.
7. If the path bar or status bar is hidden in Finder, turn it on in Finder’s **View** menu: **Show Path Bar** (⌥⌘P) and **Show Status Bar** (⌘/).
8. For **Create → Folder…** and **Create → File…**, choose **Create menu in Finder…** in Finer’s menu and enable the **Finer** extension.

macOS permission dialogs and the names of system settings use the macOS language. The Finer interface language is selected separately in Finer’s menu.

## File actions in Finder

### Delete shortcuts

Select one or more files or folders in Finder. **Delete** (⌫ or ⌦) invokes Finder’s Move to Trash command. **Shift+Delete** asks Finder to delete the selection immediately. **Confirming this action bypasses the Trash and cannot be undone.** Choose Cancel to keep the items.

Finder handles the operation and any volume-specific warnings. Holding a key does not repeat the operation. Text editing, search, renaming and other apps keep their usual keys. Turn the shortcuts off with **Delete and ⇧Delete in Finder** in Finer’s menu.

### Create a folder or file

Choose **Create menu in Finder…** in Finer and enable the **Finer** Finder extension in System Settings. macOS controls the extension separately from the other menu switches. Its context menu follows the system language.

Right-click a folder’s background and choose **Create → Folder…** or **Create → File…**. You can also right-click an existing item. A single folder targets its contents, while files target their containing folder. Check the destination in the dialog and enter a name. The suggested file extension is `.txt`. Change it or remove it to create any empty file. Existing items are never overwritten.

## Window switching with ⌘Tab

While Finer is running and the feature is checked, ⌘Tab opens a grid of every window from every app. It has separate tiles for multiple windows of the same app, minimized windows, and windows on other Spaces. Below each window thumbnail are the app icon, the window title, and the app name.

| Action | How |
| --- | --- |
| Open the grid and move forward | ⌘Tab; keep ⌘ held and press Tab |
| Move backward | ⇧⌘Tab |
| Move with the arrow keys | ← ↑ backward, → ↓ forward |
| Switch to the selected window | Release ⌘ |
| Cancel | Esc |
| Choose with the mouse | Click a tile |

Tiles are ordered by most recent use. The first press selects the next window rather than the current one. A minimized window is restored when it is selected. If the window is on another Space, Finer switches to that Space. A window of an app can be selected even when that app is already active.

Thumbnails are warmed up right after launch and kept in memory while Finer is running. By the time ⌘Tab is pressed, the previews are already in place, without flicker or gradual appearance. After switching, and whenever a window gains focus, previews are refreshed in the background.

While the feature is enabled, Finer takes over ⌘Tab from the system. Uncheck it or choose **Pause**, and the native macOS switcher returns. It also returns after Finer quits. The system symbolic keyboard shortcuts are not changed.

While the cursor is in a secure password field, macOS does not pass key presses to Finer, so the native switcher is used.

## Path bar and selection size

![Finer path bar and selection size in Finder](docs/screenshots/finder.png)

*The Finer path bar is in edit mode with the address selected; the total size of the three selected files appears at bottom left.*

### Path bar

In the standard layout, the address occupies the place of the native path bar above the status bar and starts to the right of the sidebar. If the path bar is hidden or the window is too narrow, the field appears separately. Other positions are available in **Path bar settings**. The panels follow the active window and hide when another app becomes active.

The path bar stays visible and follows the Finder window more closely as you drag it. Very fast changes of direction can still cause a brief offset.

| Action | How |
| --- | --- |
| Select the whole path | Click the field or press ⌥D in Finder |
| Copy | ⌘C for the selected text, or the button on the right for the full path |
| Go to a folder | Enter an address and press Return or the blue arrow |
| Cancel editing | Esc |
| Go up one level | The up arrow on the left |
| Show Finder’s native path temporarily | Hold ⌥ outside edit mode |

You can enter a full path, `~/Downloads`, `../`, or a local `file:///` address. Some locations, such as AirDrop, may not have a conventional path.

### Selection size

Select files or folders. Their total logical size appears at the left of the status bar. In a narrow window, or when the status bar is hidden, the total appears next to the Finer icon in the menu bar. The menu can copy the exact byte count and recalculate the size, for example after the contents of a selected folder change.

The calculation includes hidden files and the contents of packages. Nested items selected together with their parent folder are counted once. Symbolic links are counted without following them. macOS may ask separately for access to protected folders and external disks. A ≥ sign means that some items were skipped.

## Name conflicts: four buttons and Esc

![Finder name-conflict dialog with Finer’s buttons](docs/screenshots/conflict.png)

*Finder’s native name-conflict dialog with Finer’s two extra buttons. Esc presses Stop and cancels the whole operation.*

When you copy or move files, Finer places both alternative actions in Finder’s name-conflict dialog: **Keep Both** and **Skip**. The native **Stop** and **Replace** buttons remain in place. Click the button you want without holding Option. If a checkbox already occupies the free space, or the dialog is narrow, the extra button appears next to the dialog, usually below it. The buttons follow the dialog while it moves.

Finer recognizes Finder’s standard horizontal row of three buttons in every supported language, including the Portuguese and Chinese variants Finder ships. It mirrors the button titles Finder uses, so the extra buttons match the language of the active Finder dialog. To carry out the action, Finer checks the active dialog, sends an Option event only to the Finder process when needed, verifies the action title, and presses the corresponding button through Accessibility. It never makes an automatic choice.

If you press Esc in a recognized dialog, Finer presses Finder’s native **Stop** button: the copy or move is cancelled completely. Esc is intercepted only without ⌘, ⌥, ⌃, and ⇧, and only while such a dialog is open; otherwise it works normally.

If Finder does not confirm the action, Finer removes the extra buttons and leaves the original dialog in place. Use the native Option shortcut if needed. Separate folder-merge dialogs and other non-standard dialogs are not supported. If Finder shows several independent conflicts in one window, the native buttons remain until only one conflict is left in that window.

A check mark in Finer’s menu means that the feature is enabled and access is granted. A dash means that the feature is enabled but macOS is not allowing it to work. The **No access to Finder buttons…** item opens the relevant settings section; the four buttons, window switcher and Delete shortcuts require **Accessibility** (in macOS 27, **Device Control and Data Access**).

## If access disappears after an update

A locally signed app can fail to match a permission saved by macOS after a rebuild. Finer’s menu shows a dash instead of a check mark; the switch in the permissions section may look enabled but have no effect.

1. In the Finer menu, choose **No access to Finder buttons…** → **Open Settings**.
2. In macOS 27, open **Privacy & Security** → **Device Control and Data Access**, select the Finer entry, and click **Delete**. On earlier macOS versions, remove the outdated Finer or Findelier entry with the **−** button.
3. Choose **No access to Finder buttons…** → **Open Settings** in the Finer menu again. macOS asks for access again.
4. In macOS 27, enable Finer in the list that appears. On earlier macOS versions, click **+**, then ⇧⌘G, paste the saved path with ⌘V, and press Return; then enable the switch.
5. For Screen Recording, delete the old Finer entry in **Screen & System Audio Recording**, restart Finer, and allow screen recording again. If macOS asks you to restart Finer after enabling it, agree.
6. Return to Finder. If macOS offers to restart Finer, agree. Check that the Finer menu once again shows check marks next to the features.

## Privacy

Finer works only with your Mac: it uses system APIs to control Finder, does not connect to the network, and does not send telemetry. Settings are stored in the standard `local.findelier.mac` domain. The app does not modify Finder’s files.

## Build and tests

To compile the icon with Icon Composer, use Xcode 26 or later. The source artwork is at `Resources/Finer.icon/Assets/Finer.png`. If Icon Composer is not available, the build uses the supplied `Resources/Finer.icns`; macOS may draw a border around the icon in that case.

Building requires Apple’s developer tools with Swift and the macOS SDK. From the project root run:

```bash
./build.sh
./test.sh
./test.sh --ui
```

The app appears in `build/Finer.app`. The `--ui` test opens temporary AppKit windows and uses a separate pasteboard. It simulates the dialog inside its own process, does not perform operations in Finder, and also checks the window-switcher layout. On a locked screen, the part of the test that requires window focus is skipped.

The detailed development journal, technical notes, and change history (in Russian) are in [AGENTS.md](AGENTS.md).
