extension Config {
  /// How to read and change the configuration, for the owner and for agents: the text of `README.md` and of the skill.
  public static func guide(paths: ConfigPaths, productName: String) -> String {
    """
    # \(productName) configuration

    \(productName) records working time and bills it by the values in one file, `config.yaml`. This guide says how to \
    change that file. Change only what the owner asked for: rates and limits decide what clients pay.

    Reading this folder sends client names, rates, folder paths, and site and app rules to the model \
    provider of the agent that reads it.

    - \(MarkdownCode.inline(paths.config)): the configuration. The only file to edit.
    - \(MarkdownCode.inline(paths.status)): what the app made of `config.yaml`. Read it after every edit.
    - \(MarkdownCode.inline(paths.schema)): the JSON Schema of `config.yaml`.
    - \(MarkdownCode.inline(paths.guide)): this guide.

    The app writes the other three files, and an edit of them has no effect. Corrections and tracked time are not in \
    this folder and cannot be changed here.

    ## Make a change

    1. Read `status.yaml`. When its `state` is `conflict`, do not edit; see below. When it is `invalid`, the file has \
    errors from an earlier edit, which may be unfinished work of the owner: do not edit, and tell the owner. Correct \
    them only when the owner asks for it. When `state` is `current` and `fileInForce` is `false`, the file holds a \
    text that is not in force: do not edit, and tell the owner.
    2. Read `config.yaml` now, not from memory, because the app writes it too. Keep its text, to put it back if the \
    edit is refused.
    3. Change only the lines the request needs. Keep every other line, comments included. Make all changes of \
    one request in one save.
    4. Get the hash of the saved file with the command below.
    5. Wait 5 seconds, then read `status.yaml` and compare.

    \(MarkdownCode.block("shasum -a 256 < \(shellQuoted(paths.config))", language: "sh"))

    | `status.yaml` | Meaning | What to do |
    | --- | --- | --- |
    | `state` is `missing` | There was no `config.yaml`. The app writes it again | Start again from step 1 |
    | `fileSHA256` is another hash | The app has not read your edit | Read it again for up to 30 seconds. Still \
    another: the app is not running, cannot read its data, or `config.yaml` is a link. Tell the owner that the edit \
    applies from the day the app next reads it |
    | Your hash, `state` is `current`, `fileInForce` is `true` | Accepted and in force | Check that `changes` lists the \
    changes you meant, with `before` and `after`, and no others. An amount is shown without zeros at its end. Tell the \
    owner what changed and the day in `appliesFrom`. After an edit of comments or order alone, `changes` and \
    `appliesFrom` stay those of the last version that changed a value |
    | Your hash, `state` is `current`, `fileInForce` is `false` | Not in force. The app could not store your edit, the \
    file keeps changing, or the app could not write a change of its own to the file | Do not edit. Read it again for \
    up to 30 seconds. Still `false`: tell the owner that the values in the file are not in force |
    | Your hash, `state` is `invalid` | Refused. The earlier configuration stays in force | Correct what `issues` \
    lists, each with `line`, `column`, `path` and `detail`, and go on from step 4. When you cannot, put the \
    earlier text back |
    | `state` is `conflict` | Your edit met a change made in the app | Stop; see below |

    Put the earlier text back only after a refused edit. When an accepted edit was wrong, tell the owner to undo it in \
    the app.

    In the values of `status.yaml`, a backslash is doubled, and a character that nobody sees is shown as its code, such \
    as `\\u200B`. In a `path`, `~1` stands for `/` and `~0` for `~`.

    A valid edit applies at once and from today. Earlier days keep the values they had, except that `name`, \
    `archived` and the lists of clients and projects count for every day. Undo and another start day are actions of the \
    owner in the app; do not write dates in the file.

    ## When `state` is `conflict`

    The app holds a change of its own that the file does not have yet, and the file was edited in the meantime. \
    Nothing in the file is accepted until the owner has chosen in the app. Stop editing `config.yaml` and tell the \
    owner to choose "Use file" or "Use app version" in the app. `conflict` in `status.yaml` lists the values that \
    differ: `before` is the app's, `after` is the file's.

    ## Rules

    - `version: 1` is required. Everything else is optional; a key you leave out has its default.
    - Write whole numbers, `true` and `false` without quotes, and every other value in double quotes, with `"` as \
    `\\"` and `\\` as `\\\\` inside them.
    - Use only the keys below, each once per map. Anchors, aliases, tags and `<<` are refused.
    - Never change or remove the `id` of a client or project that is in force, and do not remove its item. To retire \
    one, set `archived: true`. To rename one, change its `name`.
    - Client ids and names are unique. Project ids and names are unique within their client.
    - A folder is an absolute path, without `~`. It counts for everything below it, and the longest path that \
    contains a session's folder decides. Each folder appears once in the whole file; two paths that differ only in \
    letter case are the same folder.
    - `sharedFolders` lists the folders that more than one client uses: work in them has no client unless a pin \
    or an assignment gives it one, so never give such a folder to one client to make its time count.
    - Names and folder paths hold no line breaks and no other \(RefusedCharacters.description). The \
    joiners that some scripts and emoji need are allowed.
    - `rate` and `currency` come together. `agentRate` needs both.
    - A site is a host with its `port` and `path`, where it has them. Each site appears once in the whole file among \
    the `sites` of all clients and `ignoredSites`, and each bundle identifier once among `apps` and `ignoredApps`. Two \
    bundle identifiers that differ only in letter case are the same app.
    - Write a host that is not ASCII in its ASCII form, which begins a name with `xn--`.
    - `capture` counts from the moment the edit is accepted, and not from a day. The app tells the owner of each edit \
    that switches a source on or stops excluding an app or site.

    ## Keys

    ### Top level

    \(table([
      Row(ConfigFields.version, "The version of the file format"),
      Row(ConfigFields.settings, "The values for all clients"),
      Row(ConfigFields.clients, "The clients"),
      Row(ConfigFields.ignoredFolders, "Folders whose work is ignored, each \(ConfigFields.folderPath.allowed)"),
      Row(ConfigFields.sharedFolders, "Folders that more than one client uses, each an item with its `path` alone"),
      Row(ConfigFields.ignoredSites, "Sites where time is ignored, each an item as in `sites`, without `project`"),
      Row(ConfigFields.ignoredApps, "Apps whose time is ignored, each \(ConfigFields.bundle.allowed)"),
      Row(ConfigFields.capture, "What the app records of the window in front"),
    ]))

    ### Under `settings`

    \(table([
      Row(ConfigFields.Settings.idleAfterSeconds, "The longest gap between two inputs that still counts as presence. A longer one ends it at the input before"),
      Row(ConfigFields.Settings.attendedWaitLimitSeconds, "The most that one wait for an agent counts as attended"),
      Row(ConfigFields.Settings.readingSecondsPer1000Tokens, "Reading time for each 1000 tokens of a finished response"),
      Row(ConfigFields.Settings.readingLimitSeconds, "The most reading time for one response"),
      Row(ConfigFields.Settings.agentRunLimitSeconds, "The most that one agent run counts"),
      Row(ConfigFields.Settings.roundingStepMinutes, "Hours are rounded to a multiple of this"),
      Row(ConfigFields.Settings.roundingMode, "The direction of rounding"),
    ]))

    ### In each item of `clients`

    \(table([
      Row(ConfigFields.Client.id, "Never changes. Lower-case letters and digits, with single hyphens between them"),
      Row(ConfigFields.Client.name.key, "The name in the app and in reports"),
      Row(ConfigFields.Client.archived, "Hides the client from choices. Its time still counts"),
      Row(ConfigFields.Terms.rate, "The price of an hour. Without it, reports show hours and no amount"),
      Row(ConfigFields.Terms.currency, "The currency of both rates"),
      Row(ConfigFields.Terms.agentBilled, "Whether agent time is billed"),
      Row(ConfigFields.Terms.agentRate, "The price of an hour of agent time. Without it, `rate`"),
      Row(ConfigFields.Terms.agentGrouping, "`separate`: agent hours have a line of their own. `merged`: they are added to the project's line"),
      Row(ConfigFields.Terms.attendedWaitBilled, "Whether attended waiting counts as the owner's time. If not, an agent that runs then counts as agent time"),
      Row(ConfigFields.Terms.attendedWaitLimitSeconds, "As under `settings`, for this client. Without it, that value"),
      Row(ConfigFields.Terms.roundingStepMinutes, "As under `settings`, for this client. Without it, that value"),
      Row(ConfigFields.Terms.roundingMode, "As under `settings`, for this client. Without it, that value"),
      Row(ConfigFields.Client.projects, "The projects of the client"),
      Row(ConfigFields.Client.folders, "The folders whose work belongs to the client"),
      Row(ConfigFields.Client.sites, "The sites where time belongs to the client"),
      Row(ConfigFields.Client.apps, "The apps whose time belongs to the client"),
    ]))

    ### In each item of `projects`

    \(table([
      Row(ConfigFields.Project.id, "As a client's"),
      Row(ConfigFields.Project.name.key, "The name in the app and in reports"),
      Row(ConfigFields.Project.archived, "Hides the project from choices. Its time still counts"),
    ]))

    ### In each item of `folders`

    \(table([
      Row(ConfigFields.Folder.path.key, "The folder"),
      Row(ConfigFields.Folder.project, "The `id` of a project of the same client"),
    ]))

    ### In each item of `sites`

    \(table([
      Row(ConfigFields.Site.host.key, "This host and every host below it"),
      Row(ConfigFields.Site.port, "Without it, every port. An address that names none has 80 for `http` and 443 for `https`"),
      Row(ConfigFields.Site.path, "This path and everything below it, with regard to letter case. Without it, every path"),
      Row(ConfigFields.Site.project, "The `id` of a project of the same client"),
    ]))

    ### In each item of `apps`

    \(table([
      Row(ConfigFields.App.bundle.key, "The app, without regard to letter case"),
      Row(ConfigFields.App.project, "The `id` of a project of the same client"),
    ]))

    ### Under `capture`

    \(table([
      Row(ConfigFields.Capture.windows, "Whether the window in front is recorded"),
      Row(ConfigFields.Capture.chromeTabs, "Whether the tab in front in Chrome is recorded. Counts only while `windows` is `true`"),
      Row(ConfigFields.Capture.excludedApps, "Apps that are never recorded, with those below them. Each appears once and is \(ConfigFields.bundle.allowed)"),
      Row(ConfigFields.Capture.excludedSites, "Sites that are never recorded, with every host below them. Each appears once and is \(ConfigFields.host.allowed)"),
    ]))

    \(WindowPrivacy.alwaysExcluded.sorted().map { "`\($0)`" }.joined(separator: " and ")), the password apps of macOS, \
    are always excluded and need no entry.

    The names of excluded apps and sites are in this file and in every earlier version that the app keeps. Whoever \
    reads the file reads them. An agent that reads it sends them to its model provider.

    ## Examples

    Each example is a complete, valid file. In the real file, keep what is there and add or change only the lines \
    that the example is about.

    A new client with a project and its folders. Add the item at the end of `clients`:

    ```yaml
    version: 1
    clients:
      - id: "client-a"
        name: "Client A"
        projects:
          - id: "website"
            name: "Website"
        folders:
          - path: "/Users/example/work/client-a"
          - path: "/Users/example/work/client-a/site"
            project: "website"
    ```

    A rate, with another one for agent time:

    ```yaml
    version: 1
    clients:
      - id: "client-a"
        name: "Client A"
        rate: "100"
        currency: "EUR"
        agentRate: "62.50"
    ```

    Limits for all clients, and one for a single client:

    ```yaml
    version: 1
    settings:
      idleAfterSeconds: 240
      agentRunLimitSeconds: 3600
    clients:
      - id: "client-a"
        name: "Client A"
        attendedWaitLimitSeconds: 300
    ```

    Rounding to the nearest 6 minutes, and none for a single client:

    ```yaml
    version: 1
    settings:
      roundingStepMinutes: 6
      roundingMode: "nearest"
    clients:
      - id: "client-a"
        name: "Client A"
        roundingMode: "none"
    ```

    A retired client, an ignored folder, and a folder that clients share:

    ```yaml
    version: 1
    clients:
      - id: "client-a"
        name: "Client A"
        archived: true
    ignoredFolders:
      - "/Users/example/play"
    sharedFolders:
      - path: "/Users/example/work/shared"
    ```

    """
  }

  /// For a POSIX shell, which reads every character between single quotes as it is.
  private static func shellQuoted(_ text: String) -> String {
    let inside = text.unicodeScalars.split(separator: "'", omittingEmptySubsequences: false).map(String.init)
    return "'" + inside.joined(separator: "'\\''") + "'"
  }

  /// A key with what it means. Everything else about it comes from the key.
  private struct Row {
    let key: ConfigKey
    let meaning: String

    init(_ key: ConfigKey, _ meaning: String) {
      self.key = key
      self.meaning = meaning
    }

    init<Owner, Value>(_ setting: ConfigSetting<Owner, Value>, _ meaning: String) {
      self.init(setting.field.key, meaning)
    }

    var text: String {
      let defaultText = key.isRequired ? "required" : key.defaultText.map { "`\($0)`" } ?? "none"
      return "| `\(key.name)` | \(key.type.allowed) | \(defaultText) | \(meaning) |"
    }
  }

  private static func table(_ rows: [Row]) -> String {
    (["| Key | Value | Default | Meaning |", "| --- | --- | --- | --- |"] + rows.map(\.text)).joined(separator: "\n")
  }
}
