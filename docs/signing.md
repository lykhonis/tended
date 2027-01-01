# Sign with your own certificate

Without a certificate the app is signed ad hoc, and macOS takes each build for a new app: a permission you gave to one build does not hold for the next. A certificate of your own keeps the signature the same.

1. Open Keychain Access. In its menu, choose **Certificate Assistant**, then **Create a Certificate**.
2. Enter a name, such as `Tended Local Signing`. Choose **Self Signed Root** as identity type and **Code Signing** as certificate type.
3. Select **Let me override defaults** and continue. Set the validity period to `3650` days, which is ten years. Keep everything else as it is, choose the **login** keychain at the end, and create the certificate.
4. In the **login** keychain, under **My Certificates**, open the new certificate. Under **Trust**, set only **Code Signing** to **Always Trust**, and leave every other use as it is. Close the window and enter your password.
5. Check that the certificate is listed:

   ```sh
   security find-identity -v -p codesigning
   ```

6. Set its name in `apps/mac/local.env`:

   ```sh
   SIGNING_IDENTITY="Tended Local Signing"
   ```

At each build, macOS asks whether `codesign` may use the key. Enter your password and choose **Allow**, not **Always Allow**. With **Always Allow**, any program you run could sign itself as Tended without a question and get the permissions you gave to Tended.

Do not export or share the key: who holds it can sign code that your account accepts. When the certificate expires, the build stops and says that it is not valid. Make a new one then, and allow each permission again.

To undo all this, delete the certificate and its private key in Keychain Access, and remove the line from `apps/mac/local.env`. The app is then signed ad hoc again.

The release app and the proof app are signed with the hardened runtime, and the development app is not. Debug the development app, not the installed one. When System Settings shows the app switched on under Accessibility and macOS still asks for it, remove the app's entry with the minus button and allow it again.

To check that a permission outlasts a rebuild:

1. Run this command. When macOS asks, allow **Tended Proof** under **Accessibility** in System Settings, within five minutes. Row 1 ends as `skipped` and says to run again.

   ```sh
   pnpm nx run mac:prove-windows --output-style=stream-without-prefixes -- --rows 1
   ```

2. Run it again. macOS does not ask for Accessibility, and row 1 is `passed`.
3. To compare, put `#` before the `SIGNING_IDENTITY` line in `apps/mac/local.env`, run the command once more, and remove the `#`. Row 1 says whether the build without the certificate was trusted.
4. Remove **Tended Proof** under **Accessibility** in System Settings.

To start over, do step 4 and delete `apps/mac/.build/proof/trust.json`.

To check that Tended can read the window in front, allow **Tended Proof** as above and run:

```sh
pnpm nx run mac:prove-windows --output-style=stream-without-prefixes -- --rows 2,3,8,12
```

It opens its own TextEdit and VS Code with invented files and switches between them. Row 8 measures the cost and takes 30 minutes; for a short try, add `--minutes 2`. Do not type or open anything in these two windows, and leave the Mac alone until the run ends: the windows keep coming to the front. Afterwards the run asks both apps to quit and deletes the folder with the invented files. If an app stays open, its folder stays until a later run finds the app closed. The invented files can stay listed under **Open Recent** in TextEdit.

To check that Tended can read Chrome's tab, and never a private window, read this section first and then run:

```sh
pnpm nx run mac:prove-windows --output-style=stream-without-prefixes -- --rows 2,3,5,6,7,9
```

The run starts a second Chrome with an empty profile of its own and pages from this Mac. It takes port 47613; if another program uses that port, the rows fail and say so.

1. Allow **Tended Proof** under **Accessibility** in System Settings, as above. Without it, no window is read and the rows are `skipped`.
2. When macOS asks whether **Tended Proof** may control **Google Chrome**, write down the words of the question and allow it within five minutes. Without it, rows 5, 6, 7 and 9 are `skipped`.
3. Leave the Mac alone until the run ends, but for the next step.
4. At the end of row 5, Chrome shows its page `chrome://accessibility/` for one minute. Look at the boxes under **Accessibility modes**: **Native accessibility API support**, **Web accessibility**, **Text metrics**, **Extended properties**, **Screen reader** and **HTML**. None may be on. Write down any that is, and change none. Row 5 is never `passed`, because only you can see this. It ends as `skipped` when all went well, and `failed` means a problem. Its result says one of three things: that you look at the page, that the page was opened and did not stay in front for the minute, or that the page was not opened, with the reason. Your look counts only in the first case. It also says when a reading was too slow to tell.
5. After the run, switch **Tended Proof** off under **Automation** in System Settings.

What to know before you run it:

- The Automation permission holds for every Chrome on this Mac, not only for the one the run starts, and stays until you take it away. After you have switched it off, macOS may not ask again; then switch it on by hand under **Automation** before a later run. This was not tested.
- The run makes, changes and closes windows and tabs of its own Chrome. It sends nothing to another Chrome.
- The second Chrome is the installed app. It marks Chrome as in use for Chrome's updater, in `~/Library/Google/GoogleSoftwareUpdate/Actives/com.google.Chrome`, and checks its registration there, as each start of your Chrome does.
- It shares the preferences that macOS keeps for the app Chrome, which are not in the profile.
- macOS may offer an invented page to your other devices through Handoff.
- A second Chrome stands in the Dock while the rows run.
- If that Chrome does not quit when it is asked, it stays open, and its folder below `/private/tmp/tended-proof/` stays with it. The results name the app and the folder, and so does the next run, above the table. Quit it by hand; the next run then removes the folder. A folder that could not be removed for another reason is named too and tried again by the next run.
- No question about the Keychain is expected. If one comes, deny it and stop the run.

Ctrl-C does not stop a run. This does, from another terminal window:

```sh
pkill -INT -x TrackerWindowProof
```
