# Development

The app is tested with opencode 2.6.7, and it does not check the version.

```sh
pnpm check
```

`pnpm check` runs lint, typecheck, and test for every project. CI runs the same targets on each pull request for the projects the change affects, and runs `pnpm check` and the release bundle on `main`.

To try the app inside the separate opencode, not your own, run:

```sh
pnpm nx run mac:run-sandbox --output-style=stream
```

It prints a command that sends a prompt there. What it records is deleted when it ends.

## All commands

| Command                                                                                                        | What it does                                                                                                                                                                                        |
| -------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `pnpm check`                                                                                                   | Lint, typecheck, and test every project.                                                                                                                                                            |
| `pnpm format`                                                                                                  | Format every project.                                                                                                                                                                               |
| `pnpm nx run mac:run`                                                                                          | Build the debug app and run it in the terminal; Ctrl-C ends it.                                                                                                                                     |
| `pnpm nx run mac:run:release`                                                                                  | Build the release app and run it in the terminal; Ctrl-C ends it.                                                                                                                                   |
| `pnpm nx run mac:run-sandbox --output-style=stream`                                                            | Run the debug app inside the separate opencode, not your own. It prints a command that sends a prompt there.                                                                                        |
| `pnpm nx run mac:run-sandbox:sample-day --output-style=stream`                                                 | The same, with the plugin installed and an invented day whose sessions go on for half an hour.                                                                                                      |
| `TRACKER_INVENTED_IMPORT=finished pnpm nx run mac:run-sandbox-sample`                                          | Run the debug app there on sample data and play an invented import, which stores nothing; or `failed`.                                                                                              |
| `pnpm nx run mac:bundle:release`                                                                               | Build the release app bundle.                                                                                                                                                                       |
| `pnpm nx run mac:install`                                                                                      | Build the release app and put it into the Applications folder.                                                                                                                                      |
| `pnpm nx run mac:prove-windows --output-style=stream-without-prefixes`                                         | Check that a permission from macOS outlasts a rebuild. macOS asks for Accessibility; add `-- --dry` to avoid it. Without `-- --rows 1` it also opens apps and switches between them for 30 minutes. |
| `pnpm nx run mac:export-icon`                                                                                  | Export the light and dark app icon images to `apps/mac/Assets/Exported`, with Icon Composer's `ictool` from Xcode.                                                                                  |
| `pnpm nx run opencode-sandbox:verify`                                                                          | Check that the separate opencode stays apart from your own.                                                                                                                                         |
| `pnpm nx run opencode-plugin:proof --output-style=static`                                                      | Test the plugin in the separate opencode. Run it after a change to the plugin and for a new opencode version.                                                                                       |
| `pnpm nx run opencode-plugin:proof-live --output-style=stream-without-prefixes`                                | Test the terminal part in real terminal windows; it tells you each step. Run it after a change to the terminal part.                                                                                |
| `pnpm nx run opencode-plugin:proof-live-report --output-style=static --report=<spool folder> --rows=<letters>` | Show the result of a kept `proof-live` recording again.                                                                                                                                             |

To sign the app with your own certificate, see [signing.md](signing.md).
