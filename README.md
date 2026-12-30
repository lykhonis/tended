<picture><source media="(prefers-color-scheme: dark)" srcset="apps/mac/Assets/Exported/icon-dark.png"><img src="apps/mac/Assets/Exported/icon-light.png" width="112" alt=""></picture>

# Tended

**Billable hours, quietly kept.**

Time per client for developers who work with coding agents. Native on your Mac, and your data stays there.

[![CI](https://github.com/lykhonis/tended/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/lykhonis/tended/actions/workflows/ci.yml) ![License: MIT](https://img.shields.io/badge/License-MIT-blue?style=flat) ![macOS 27 or later](https://img.shields.io/badge/macOS-27%2B-blue?style=flat) ![Swift 6.2](https://img.shields.io/badge/Swift-6.2-blue?style=flat)

> [!NOTE]
> In active development. Not everything described here is in the app yet, and there is no download: build it from this repository.

## Why

Agents changed how billable work looks. An agent works for one client while you work for another, or while you take a break. Several agents run at once. A timer that you start and stop misses the work you do not start, and a guess at the end of the week gets it wrong. Clients ask what they pay for, and the answer has to show which part was your attention and which part was an agent's.

Here is one example:

| Time           | What happens                                               | Client A                    | Client B                     |
| -------------- | ---------------------------------------------------------- | --------------------------- | ---------------------------- |
| 10:00 to 10:05 | You wait for the agent of client A.                        | 5 minutes of your attention |                              |
| 10:05 to 10:30 | You work for client B while the agent of client A goes on. | 25 minutes of agent time    | 25 minutes of your attention |

Both are true at once. Tended keeps the two kinds of time apart, so each can have its own rate.

## How

1. An opencode plugin notes when sessions, prompts and agent runs start and stop, including those of subagents. For each session it keeps the time and the folder. Its terminal part also notes which session is in front.
2. The Mac app notes when you were at the Mac: input, sleep, wake, and screen lock.
3. A folder decides the client. The longest folder path that contains a session's folder gives its client and project. A correction or a pin can change that.
4. Your attention and agent time are counted apart, and each has its own rate. Waiting for an agent counts as your attention while a session of that client is in front, up to a limit that you can set. Agent time leaves out the waits for you.
5. The day of each client is rounded once, in steps of a set number of minutes, and then shared over its projects. By default the step is 15 minutes and the rounding is up. Hours are shown with two decimals.

Everything is stored on this Mac, in a local database. While the app runs, you start and stop nothing.

## What

Tended is:

- A menu bar app. Its popover shows whether recording works and the day so far: the minutes with input in each half hour, and what was recorded today.
- Hours per client and project, from the rates in the settings, for a day or a period. Amounts are shown in the currency of each rate.
- An import of past opencode sessions, for a time in which nothing was recorded. It only reads opencode's sessions and changes nothing there.
- Reports for a client over a period, in CSV and Markdown. A saved report can be compared with a later one.
- Settings in one YAML file, `config.yaml`, with clients, projects, folders, rates and rounding. You or an agent can edit it. A guide and a JSON Schema come with it, and the app writes a status file that says whether the file is valid.

## Get started

You need a Mac with macOS 27 and Xcode 27, Node 24.15.0, pnpm 10.34.10, and opencode. The app is tested with opencode 2.6.7, and it does not check the version.

1. Clone the repository:

   ```sh
   git clone https://github.com/lykhonis/tended.git
   cd tended
   ```

2. Install the dependencies:

   ```sh
   pnpm install
   ```

3. Create your local settings, and set `BUNDLE_ID_PREFIX` in `apps/mac/local.env` to a prefix of your own, such as `com.yourname`:

   ```sh
   cp apps/mac/local.env.example apps/mac/local.env
   ```

4. Build the app and put it into `/Applications`. Quit Tended first if it runs, because the install stops otherwise:

   ```sh
   pnpm nx run mac:install
   ```

5. Open Tended from `/Applications`. It runs from the menu bar and has no Dock icon.

6. Open its popover and choose **Install plugin…**, then **Install** in the confirmation. The plugin goes into the configuration folder of opencode.

7. Send a prompt in a new opencode session. Tended records from the next session on.

To remove the plugin, open **Settings…** from the popover, choose **Recording**, then **Remove…** and confirm. Recording stops, and what was recorded stays in `~/Library/Application Support/Tended`. To delete that data too, quit Tended, then delete that folder. This cannot be undone. Then move `Tended.app` to the Trash.

## Privacy

Tended records:

- when each opencode session starts, runs, and ends, with its ID, title, folder, and project;
- the output token count of each finished reply;
- when a permission or a form is asked and answered, with its ID and kind;
- which opencode session is in front, and whether its terminal has focus;
- the time of your last input, which tells whether you were active, not which keys or where;
- sleep, wake, screen lock and unlock, and time zone changes.

Tended does not record the text of prompts or answers. A prompt keeps only its message ID and whether it was automated. A session title is recorded, and opencode can make a title from the first prompt, so a title can reflect what that prompt was about.

What is recorded stays on this Mac, in `~/Library/Application Support/Tended`. Tended sends nothing: it has no network code. opencode sends your prompts to its model provider as it does without Tended.

If you ask an agent to read or edit the settings file, the agent reads client names, rates and folder paths, and they go to that agent's model provider. The guide in the file says so.

## Development

```sh
pnpm check
```

`pnpm check` runs lint, typecheck, and test for every project. CI runs the same targets on each pull request for the projects the change affects, and runs `pnpm check` and the release bundle on `main`.

To try the app inside the separate opencode, not your own, run:

```sh
pnpm nx run mac:run-sandbox --output-style=stream
```

It prints a command that sends a prompt there. What it records is deleted when it ends.

<details>
<summary>All commands</summary>

| Command                                                                                                        | What it does                                                                                                         |
| -------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------- |
| `pnpm check`                                                                                                   | Lint, typecheck, and test every project.                                                                             |
| `pnpm format`                                                                                                  | Format every project.                                                                                                |
| `pnpm nx run mac:run`                                                                                          | Build the debug app and run it in the terminal; Ctrl-C ends it.                                                      |
| `pnpm nx run mac:run:release`                                                                                  | Build the release app and run it in the terminal; Ctrl-C ends it.                                                    |
| `pnpm nx run mac:run-sandbox --output-style=stream`                                                            | Run the debug app inside the separate opencode, not your own. It prints a command that sends a prompt there.         |
| `pnpm nx run mac:run-sandbox:sample-day --output-style=stream`                                                 | The same, with the plugin installed and an invented day whose sessions go on for half an hour.                       |
| `TRACKER_INVENTED_IMPORT=finished pnpm nx run mac:run-sandbox-sample`                                          | Run the debug app there on sample data and play an invented import, which stores nothing; or `failed`.               |
| `pnpm nx run mac:bundle:release`                                                                               | Build the release app bundle.                                                                                        |
| `pnpm nx run mac:install`                                                                                      | Build the release app and put it into the Applications folder.                                                       |
| `pnpm nx run mac:prove-windows --output-style=static`                                                          | Check that a permission from macOS outlasts a rebuild. macOS asks for Accessibility; add `-- --dry` to avoid it.     |
| `pnpm nx run mac:export-icon`                                                                                  | Export the light and dark app icon images to `apps/mac/Assets/Exported`, with Icon Composer's `ictool` from Xcode.   |
| `pnpm nx run opencode-sandbox:verify`                                                                          | Check that the separate opencode stays apart from your own.                                                          |
| `pnpm nx run opencode-plugin:proof --output-style=static`                                                      | Test the plugin in the separate opencode. Run it after a change to the plugin and for a new opencode version.        |
| `pnpm nx run opencode-plugin:proof-live --output-style=stream-without-prefixes`                                | Test the terminal part in real terminal windows; it tells you each step. Run it after a change to the terminal part. |
| `pnpm nx run opencode-plugin:proof-live-report --output-style=static --report=<spool folder> --rows=<letters>` | Show the result of a kept `proof-live` recording again.                                                              |

</details>

### Sign with your own certificate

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
   pnpm nx run mac:prove-windows --output-style=static -- --rows 1
   ```

2. Run it again. macOS does not ask for Accessibility, and row 1 is `passed`.
3. To compare, put `#` before the `SIGNING_IDENTITY` line in `apps/mac/local.env`, run the command once more, and remove the `#`. Row 1 says whether the build without the certificate was trusted.
4. Remove **Tended Proof** under **Accessibility** in System Settings.

To start over, do step 4 and delete `apps/mac/.build/proof/trust.json`.

## Contributing

Issues are welcome, for bugs, questions and ideas: [github.com/lykhonis/tended/issues](https://github.com/lykhonis/tended/issues). Pull requests are not accepted.

## License

[MIT](LICENSE)
