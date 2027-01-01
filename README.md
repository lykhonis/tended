<picture><source media="(prefers-color-scheme: dark)" srcset="apps/mac/Assets/Exported/icon-dark.png"><img src="apps/mac/Assets/Exported/icon-light.png" width="112" alt=""></picture>

# Tended

**Billable hours, quietly kept.**

Time per client for developers who work with coding agents. Native on your Mac, and your data stays there.

[![CI](https://github.com/lykhonis/tended/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/lykhonis/tended/actions/workflows/ci.yml) ![License: MIT](https://img.shields.io/badge/License-MIT-blue?style=flat) ![macOS 27 or later](https://img.shields.io/badge/macOS-27%2B-blue?style=flat) ![Swift 6.2](https://img.shields.io/badge/Swift-6.2-blue?style=flat)

> [!NOTE]
> In active development. Not everything described here is in the app yet, and there is no download: build it from this repository.

## Why

You start an agent on one client's work, then switch to another client or take a break. The agent keeps going. Whose time is that?

A timer that you start and stop can't tell, and a guess at the end of the week gets it wrong. Tended counts your attention and your agents' time apart, so you can bill each at its own rate and show a client which was which.

## Features

- **Hours per client**: time per client and project for a day or a period, with amounts from your rates.
- **Two kinds of time**: your attention and agent time are counted apart, each with its own rate.
- **No timer**: sessions and agent runs are recorded as they happen.
- **Import of past sessions**: bring in opencode sessions for a time in which nothing was recorded.
- **Client reports**: a period as CSV or Markdown, and a comparison with a later one.
- **One settings file**: clients, projects, folders and rates in `config.yaml`, edited by you or an agent.

[How the hours are counted](docs/how-it-works.md)

## Privacy

What Tended records stays on this Mac; the app has no network code. It does not record the text of prompts or answers, but a session title is recorded.

[What is recorded, and what is not](docs/privacy.md)

## Get started

You need a Mac with macOS 27 and Xcode 27, Node 24.15.0, pnpm 10.34.10, and opencode.

```sh
git clone https://github.com/lykhonis/tended.git
cd tended
pnpm install
cp apps/mac/local.env.example apps/mac/local.env
# In apps/mac/local.env, set BUNDLE_ID_PREFIX to a prefix of your own, such as com.yourname.
# Quit Tended first if it runs, because the install stops otherwise.
pnpm nx run mac:install
```

Open Tended from `/Applications` and choose **Install plugin…** in its popover, then **Install** in the confirmation. Send a prompt in a new opencode session; Tended records from the next session on. To remove it, see [Remove Tended](docs/privacy.md#remove-tended).

## Development

- `pnpm check`: lint, typecheck, and test every project.
- `pnpm nx run mac:run-sandbox --output-style=stream`: run the debug app inside the separate opencode, not your own.

[All commands](docs/development.md) · [Sign with your own certificate](docs/signing.md)

## Contributing

Issues are welcome, for bugs, questions and ideas: [github.com/lykhonis/tended/issues](https://github.com/lykhonis/tended/issues). Pull requests are not accepted.

## License

[MIT](LICENSE)
