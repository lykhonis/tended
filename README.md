# Tended

A native macOS menu bar app that tracks time per client and project for contractors who work through coding agents. All data stays on the Mac.

Status: in development. It records activity and shows today's; it does not yet assign time to clients. There is no download: build and install it from this repository.

## Checks

```sh
pnpm install
pnpm check
```

`pnpm check` runs lint, typecheck, and test for every project. CI runs the same targets on every pull request, limited to the projects the change affects, and runs `pnpm check` and the release bundle on `main`.

## Commands

One-time setup: `cp apps/mac/local.env.example apps/mac/local.env`, then set `BUNDLE_ID_PREFIX` in it.

The app runs from the menu bar and has no Dock icon. It records only after you install its opencode plugin, which the popover offers. A debug build installs the plugin only in the separate opencode, so try it with `mac:run-sandbox`; what it records there is deleted when it ends.

`mac:install` replaces an older copy of the app, but not while it runs: quit it first.

| Command                                                                                                        | What it does                                                                                                                    |
| -------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------- |
| `pnpm check`                                                                                                   | Lint, typecheck, and test every project.                                                                                        |
| `pnpm format`                                                                                                  | Format every project.                                                                                                           |
| `pnpm nx run mac:run`                                                                                          | Build the debug app and run it in the terminal; Ctrl-C ends it.                                                                 |
| `pnpm nx run mac:run:release`                                                                                  | Build the release app and run it in the terminal; Ctrl-C ends it.                                                               |
| `pnpm nx run mac:run-sandbox --output-style=stream`                                                            | Run the debug app inside the separate opencode, not your own. It prints a command that sends a prompt there.                    |
| `pnpm nx run mac:run-sandbox:sample-day --output-style=stream`                                                 | The same, with invented activity for today.                                                                                     |
| `pnpm nx run mac:bundle:release`                                                                               | Build the release app bundle.                                                                                                   |
| `pnpm nx run mac:install`                                                                                      | Build the release app and put it into the Applications folder.                                                                  |
| `pnpm nx run opencode-sandbox:verify`                                                                          | Check that the separate opencode stays apart from your own.                                                                     |
| `pnpm nx run opencode-plugin:proof --output-style=static`                                                      | Test the plugin in the separate opencode, in a few minutes. Run it after a change to the plugin and for a new opencode version. |
| `pnpm nx run opencode-plugin:proof-live --output-style=stream-without-prefixes`                                | Test the terminal part in real terminal windows; it tells you each step. Run it after a change to the terminal part.            |
| `pnpm nx run opencode-plugin:proof-live-report --output-style=static --report=<spool folder> --rows=<letters>` | Show the result of a kept `proof-live` recording again.                                                                         |

## License

[MIT](LICENSE)
