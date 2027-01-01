# How it works

## Why

Agents changed how billable work looks. An agent works for one client while you work for another, or while you take a break. Several agents run at once. A timer that you start and stop misses the work you do not start, and a guess at the end of the week gets it wrong. Clients ask what they pay for, and the answer has to show which part was your attention and which part was an agent's.

Here is one example:

| Time           | What happens                                               | Client A                    | Client B                     |
| -------------- | ---------------------------------------------------------- | --------------------------- | ---------------------------- |
| 10:00 to 10:05 | You wait for the agent of client A.                        | 5 minutes of your attention |                              |
| 10:05 to 10:30 | You work for client B while the agent of client A goes on. | 25 minutes of agent time    | 25 minutes of your attention |

Both are true at once. Tended keeps the two kinds of time apart, so each can have its own rate.

## How

1. An opencode plugin notes when sessions, prompts and agent runs start and stop, including those of subagents. For each session it keeps the time and the folder. Its terminal part also notes which session is in front. The plugin goes into the configuration folder of opencode.
2. The Mac app notes when you were at the Mac: input, sleep, wake, and screen lock.
3. A folder decides the client. The longest folder path that contains a session's folder gives its client and project. A correction or a pin can change that.
4. Your attention and agent time are counted apart, and each has its own rate. Waiting for an agent counts as your attention while a session of that client is in front, up to a limit that you can set. Agent time leaves out the waits for you.
5. The day of each client is rounded once, in steps of a set number of minutes, and then shared over its projects. By default the step is 15 minutes and the rounding is up. Hours are shown with two decimals.

Everything is stored on this Mac, in a local database. While the app runs, you start and stop nothing.

## What

Tended is:

- A menu bar app, with no Dock icon. Its popover shows whether recording works and the day so far: the minutes with input in each half hour, and what was recorded today.
- Hours per client and project, from the rates in the settings, for a day or a period. Amounts are shown in the currency of each rate.
- An import of past opencode sessions, for a time in which nothing was recorded. It only reads opencode's sessions and changes nothing there.
- Reports for a client over a period, in CSV and Markdown. A saved report can be compared with a later one.
- Settings in one YAML file, `config.yaml`, with clients, projects, folders, rates and rounding. You or an agent can edit it. A guide and a JSON Schema come with it, and the app writes a status file that says whether the file is valid.
