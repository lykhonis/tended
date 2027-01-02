# Privacy

Tended records:

- when each opencode session starts, runs, and ends, with its ID, title, folder, and project;
- the output token count of each finished reply;
- when a permission or a form is asked and answered, with its ID and kind;
- which opencode session is in front, and whether its terminal has focus;
- the time of your last input, which tells whether you were active, not which keys or where;
- sleep, wake, screen lock and unlock, and time zone changes.

Tended does not record the text of prompts or answers. A prompt keeps only its message ID and whether it was automated. A session title is recorded, and opencode can make a title from the first prompt, so a title can reflect what that prompt was about.

What is recorded stays on this Mac, in `~/Library/Application Support/Tended`. Tended sends nothing: it has no network code. opencode sends your prompts to its model provider as it does without Tended.

If you ask an agent to read or edit the settings file, the agent reads client names, rates, folder paths, and site and app rules, and they go to that agent's model provider. The guide in the file says so.

## Remove Tended

To remove the plugin, open **Settings…** from the popover, choose **Recording**, then **Remove…** and confirm. Recording stops, and what was recorded stays in `~/Library/Application Support/Tended`. To delete that data too, quit Tended, then delete that folder. This cannot be undone. Then move `Tended.app` to the Trash.
