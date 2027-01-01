# Calendar Mirror

Copies your private iCloud calendars into your Google work calendar, as private events with all details. Your colleagues see "Busy".

It's a Mac app without a window that runs every five minutes while the Mac is awake. Change entries only in your private calendars, and the copies follow.

## Setup

You need macOS 27, Xcode with Swift 6.4 and an Apple Account.

1. In Xcode, create an "Apple Development" certificate under Settings > Accounts > Manage Certificates. If the build doesn't find it, also install "Worldwide Developer Relations - G3" from [Apple's page](https://www.apple.com/certificateauthority/).

2. Build the app and link its command into your `PATH`:

   ```sh
   scripts/build
   ln -s "$PWD/bin/calendar-mirror" ~/.local/bin/
   ```

3. With your work account, create a Google client [for personal use](https://console.cloud.google.com/auth/overview/personal) of the type "Desktop app" and download its JSON file. Then [turn on the Calendar API](https://console.cloud.google.com/flows/enableapi?apiid=calendar-json.googleapis.com) for its project.

4. Write your settings into `~/.config/calendar-mirror/settings.json`. `full` copies all details, `busy` only the times:

   ```json
   {
     "sources": [
       { "calendar": "Private", "details": "full" },
       { "calendar": "Family", "details": "busy" }
     ],
     "target": { "calendar": "primary" }
   }
   ```

5. Sign in, see what would be copied, and switch it on:

   ```sh
   calendar-mirror signin ~/Downloads/client_secret.json
   calendar-mirror plan
   calendar-mirror start
   ```

`calendar-mirror` alone lists all commands. Before you change the target calendar or your Google account, run `calendar-mirror clear`, or the old copies stay.

## Optional settings

| Setting        | Default | Meaning                                                                                                                                             |
| -------------- | ------- | --------------------------------------------------------------------------------------------------------------------------------------------------- |
| `target.label` | none    | ID of a label for all copies, as [Google's APIs Explorer](https://developers.google.com/workspace/calendar/api/v3/reference/calendars/get) shows it |
| `target.title` | "Busy"  | title for entries without one, and for all from a `busy` calendar                                                                                   |
| `windowDays`   | 365     | how many days ahead to copy                                                                                                                         |

## Who can still read the details

Everyone who may change events in your work calendar, your Workspace admins and apps connected to it. Keep what they shouldn't read in a `busy` calendar.
